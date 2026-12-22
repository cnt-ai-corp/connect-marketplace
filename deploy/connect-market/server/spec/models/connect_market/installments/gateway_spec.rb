require 'rails_helper'

RSpec.describe ConnectMarket::Installments::Gateway do
  let!(:store) { create(:store, default: true).tap { |shop| create(:market, store: shop, currency: 'RUB') } }
  let(:seller) { create(:seller, :approved, store:) }
  let(:category) { create(:category, name: 'Phones') }
  let(:product) { create(:product, store:, seller:, categories: [category]).tap { |item| item.default_variant.set_price('RUB', BigDecimal('500')) } }
  let(:client) { FakeInstallmentsClient.new }
  let(:account) do
    ConnectMarket::Installments::Account.create!(seller:, merchant_id: 'merchant-1', status: 'approved', enabled: true)
  end
  let(:order) do
    create(:order_with_line_items, store:, currency: 'RUB', line_items_price: BigDecimal('500'), variants: [product.default_variant])
  end
  let(:gateway) do
    ConnectMarket::Installments::Gateway.create!(store:, name: 'Рассрочка', active: false,
                                                 storefront_visible: true, capture_method: 'manual')
  end

  before do
    @audience_mode = ConnectMarket::Installments::Audience.mode
    ConnectMarket::Installments::Audience.mode = 'live'
    ENV['CONNECT_STOREFRONT_URL'] = 'https://market.example'
    ConnectMarket::Installments::Client.adapter = client
    ConnectMarket::Installments::CategoryCode.create!(category:, code: 'electronics')
    stub_const('ConnectMarket::Installments::Hold', Class.new { def self.extend(_session, **) = true })
    account
  end

  after do
    ConnectMarket::Installments::Client.adapter = nil
    ConnectMarket::Installments::Audience.mode = @audience_mode
    ENV.delete('CONNECT_STOREFRONT_URL')
  end

  describe 'visibility' do
    it 'is offered when every condition holds' do
      expect(gateway.available_for_order?(order)).to be(true)
    end

    it 'is hidden when no gateway is described' do
      ConnectMarket::Installments::Client.adapter = nil
      expect(gateway.available_for_order?(order)).to be(false)
    end

    it 'is hidden when the seller account is switched off' do
      account.update!(enabled: false)
      expect(gateway.available_for_order?(order)).to be(false)
    end

    it 'is hidden when the purchase is not in roubles' do
      order.update_column(:currency, 'USD')
      expect(gateway.available_for_order?(order.reload)).to be(false)
    end

    it 'is hidden when a product has no installment category' do
      ConnectMarket::Installments::CategoryCode.delete_all
      expect(gateway.available_for_order?(order)).to be(false)
    end

    it 'is hidden when store balance pays part of the purchase and no contract is signed' do
      allow(order).to receive(:total_applied_store_credit).and_return(BigDecimal('1'))
      expect(gateway.available_for_order?(order)).to be(false)
    end

    it 'stays offered for a contract already signed, even after the account was switched off' do
      session = gateway.create_payment_session(order: order)
      client.set(session.external_id, state: 'signed')
      ConnectMarket::Installments::Sync.call(session)
      account.update!(enabled: false)

      expect(gateway.available_for_order?(order.reload)).to be(true)
    end
  end

  describe '#create_payment_session' do
    it 'takes the amount from the order, ignoring a figure sent by the client' do
      session = gateway.create_payment_session(order: order, amount: 1)

      expect(session.amount).to eq(order.total)
      expect(session.external_id).to start_with('fake-')
    end

    it 'does not send a return address supplied by the client' do
      gateway.create_payment_session(order: order, external_data: { 'return_url' => 'https://evil.example' })

      request = client.calls.find { |call| call.first == :create }[1]
      expect(request[:return_url]).to eq('https://market.example/api/installments/return')
    end

    it 'returns the same operation when nothing changed' do
      first = gateway.create_payment_session(order: order)
      second = gateway.create_payment_session(order: order)

      expect(second.id).to eq(first.id)
      expect(client.calls.count { |call| call.first == :create }).to eq(1)
    end

    it 'cancels the old operation and creates a new one after the cart changed' do
      first = gateway.create_payment_session(order: order)
      order.line_items.first.update!(quantity: 2)
      order.reload.recalculate_totals!

      second = gateway.create_payment_session(order: order.reload)

      expect(second.id).not_to eq(first.id)
      expect(first.reload.status).to eq('canceled')
      expect(client.calls.map(&:first)).to include(:cancel)
    end

    it 'closes the old contract and opens a new one when the gateway answers that the old one had expired' do
      first = gateway.create_payment_session(order: order)
      # The gateway's answer to the cancel, as HttpClient reads an expired contract.
      client.cancel_result = :canceled
      order.line_items.first.update!(quantity: 2)
      order.reload.recalculate_totals!

      second = gateway.create_payment_session(order: order.reload)

      expect(second.id).not_to eq(first.id)
      expect(second.installment_operation.state).to eq('open')
      expect(first.reload.installment_operation.state).to eq('canceled')
      expect(first.reload.status).to eq('canceled')
    end

    it 'creates nothing when the old operation cannot be canceled' do
      gateway.create_payment_session(order: order)
      client.cancel_result = :refused
      order.line_items.first.update!(quantity: 2)
      order.reload.recalculate_totals!

      expect { gateway.create_payment_session(order: order.reload) }
        .to raise_error(Spree::Core::GatewayError)
      expect(ConnectMarket::Installments::Operation.count).to eq(1)
    end

    it 'refuses when the gateway is unavailable, and leaves no open session' do
      client.unavailable!

      expect { gateway.create_payment_session(order: order) }.to raise_error(Spree::Core::GatewayError)
      expect(Spree::PaymentSession.where(payment_method: gateway, status: 'pending').count).to eq(0)
    end

    it 'works for a buyer without an email address' do
      order.update!(email: "sub-1@no-email.id.cnt.me")

      expect(gateway.create_payment_session(order: order.reload)).to be_persisted
    end
  end

  describe 'a contract the gateway returns again' do
    it 'moves the one operation to the new session, and the earlier session gives up the id and is closed' do
      first = gateway.create_payment_session(order: order)
      earlier = client.fetch(first.external_id)
      allow(client).to receive(:create).and_return(earlier)
      order.line_items.first.update!(quantity: 2)
      order.reload.recalculate_totals!

      second = gateway.create_payment_session(order: order.reload)

      operations = ConnectMarket::Installments::Operation.where(operation_id: earlier.id)
      expect(operations.count).to eq(1)
      expect(operations.first.payment_session).to eq(second)
      expect(second.reload.external_id).to eq(earlier.id)
      expect(first.reload.external_id).to eq("replaced-#{first.prefixed_id}")
      expect(first.status).to eq('canceled')
      # Refunds, voids and captures find the operation by its id, which now leads to the new session.
      expect(gateway.send(:operation_for, earlier.id).payment_session).to eq(second)
    end

    it 'refuses a contract whose earlier session is completed, and closes the new session' do
      first = gateway.create_payment_session(order: order)
      first.update!(status: 'completed')
      allow(client).to receive(:create).and_return(client.fetch(first.external_id))
      order.line_items.first.update!(quantity: 2)
      order.reload.recalculate_totals!

      expect { gateway.create_payment_session(order: order.reload) }
        .to raise_error(Spree::Core::GatewayError, I18n.t('connect_market.installments.errors.already_placed'))

      expect(ConnectMarket::Installments::Operation.where(operation_id: first.external_id).count).to eq(1)
      expect(ConnectMarket::Installments::Operation.find_by(operation_id: first.external_id).payment_session).to eq(first)
      expect(first.reload.status).to eq('completed')
      expect(first.reload.external_id).not_to start_with('replaced-')
      expect(Spree::PaymentSession.where(payment_method: gateway, status: 'pending')).to be_empty
    end
  end

  describe 'the QR link at creation' do
    let(:remote_with_qr) do
      FakeInstallmentsClient::Operation.new(id: 'fake-qr-1', state: 'open', url: 'https://gateway.test/qr', expires_at: 30.minutes.from_now,
                                            amount_minor: 50_000, currency: 'RUB', cancelable: true, reason: nil,
                                            qr_url: 'https://qr.example.test/x', awaiting_customer: true)
    end

    before { allow(client).to receive(:create).and_return(remote_with_qr) }

    around do |example|
      ENV.delete('CONNECT_INSTALLMENTS_QR')
      example.run
      ENV.delete('CONNECT_INSTALLMENTS_QR')
    end

    it 'stores the QR link and the waiting flag when the feature is on, and keeps the redirect address' do
      ENV['CONNECT_INSTALLMENTS_QR'] = '1'

      session = gateway.create_payment_session(order: order.reload)

      expect(session.reload.external_data).to include('qr_url' => 'https://qr.example.test/x', 'awaiting_customer' => true)
      expect(session.external_data).to have_key('redirect_url')
    end

    it 'stores no QR data when the feature is off' do
      session = gateway.create_payment_session(order: order.reload)

      expect(session.reload.external_data.keys).to eq(['redirect_url'])
    end
  end

  describe 'the fingerprint of a purchase' do
    it 'changes when an item is swapped for another of the same price' do
      before_swap = ConnectMarket::Installments::Fingerprint.for(order)
      other = create(:product, store:, seller:, categories: [category])
      order.line_items.first.update!(variant: other.default_variant)

      expect(ConnectMarket::Installments::Fingerprint.for(order.reload)).not_to eq(before_swap)
    end
  end

  describe 'refunds and voids' do
    let!(:session) { gateway.create_payment_session(order: order) }

    it 'refuses a partial refund' do
      expect { gateway.credit(BigDecimal('1'), session.external_id, {}) }
        .to raise_error(Spree::Core::GatewayError, I18n.t('connect_market.installments.errors.whole_only'))
    end

    it 'raises when the gateway refuses a void' do
      client.cancel_result = :refused

      expect { gateway.void(session.external_id) }.to raise_error(Spree::Core::GatewayError)
    end

    it 'answers a void with a clear error when the gateway is down, and the session is unchanged' do
      client.unavailable!

      expect { gateway.void(session.external_id) }.to raise_error(Spree::Core::GatewayError)
      expect(session.reload.status).to eq('pending')
    end

    it 'answers a credit with a clear error when the gateway is down' do
      client.unavailable!

      expect { gateway.credit(session.amount, session.external_id, {}) }.to raise_error(Spree::Core::GatewayError)
    end

    it 'raises the refused message when the gateway raises a refusal on void' do
      allow(client).to receive(:cancel).and_raise(ConnectMarket::Installments::Client::Refused, 'key revoked')

      expect { gateway.void(session.external_id) }
        .to raise_error(Spree::Core::GatewayError, I18n.t('connect_market.installments.errors.refused'))
      expect(session.reload.status).to eq('pending')
    end

    it 'answers a void locally once the contract is canceled, without asking the gateway again' do
      ConnectMarket::Installments::Operation.find_by!(operation_id: session.external_id).update!(state: 'canceled')
      calls_before = client.calls.size

      expect(gateway.void(session.external_id).success?).to be(true)
      expect(client.calls.size).to eq(calls_before)
    end
  end

  describe 'an earlier contract before a new one is opened' do
    let!(:first) { gateway.create_payment_session(order: order) }

    it 'keeps a contract the buyer signed meanwhile, even after its 30 minutes ran out' do
      client.set(first.external_id, state: 'signed')
      first.update!(expires_at: 1.minute.ago)

      expect(gateway.create_payment_session(order: order.reload).id).to eq(first.id)
      expect(client.calls.map(&:first)).not_to include(:cancel)
    end

    it 'keeps a contract the gateway is still settling, and does not cancel it again' do
      order.line_items.first.update!(quantity: 2)
      order.reload.recalculate_totals!
      client.set(first.external_id, state: 'canceling')

      expect { gateway.create_payment_session(order: order.reload) }
        .to raise_error(Spree::Core::GatewayError, I18n.t('connect_market.installments.errors.busy'))
      expect(client.calls.map(&:first)).not_to include(:cancel)
    end

    it 'cancels an open contract whose time ran out and opens a new one' do
      first.update!(expires_at: 1.minute.ago)

      second = gateway.create_payment_session(order: order.reload)
      expect(second.id).not_to eq(first.id)
      expect(first.reload.status).to eq('canceled')
    end

    it 'does not cancel a contract the gateway has already declined' do
      order.line_items.first.update!(quantity: 2)
      order.reload.recalculate_totals!
      client.set(first.external_id, state: 'declined')

      second = gateway.create_payment_session(order: order.reload)
      expect(second).to be_persisted
      expect(client.calls.map(&:first)).not_to include(:cancel)
    end

    it 'raises busy when the gateway cannot be read first' do
      client.unavailable!

      expect { gateway.create_payment_session(order: order.reload) }
        .to raise_error(Spree::Core::GatewayError, I18n.t('connect_market.installments.errors.busy'))
    end

    it 'keeps the old contract open and opens no new one when the gateway refuses the cancel' do
      order.line_items.first.update!(quantity: 2)
      order.reload.recalculate_totals!
      allow(client).to receive(:cancel).and_raise(ConnectMarket::Installments::Client::Refused, 'key revoked')

      expect { gateway.create_payment_session(order: order.reload) }
        .to raise_error(Spree::Core::GatewayError, I18n.t('connect_market.installments.errors.busy'))
      expect(first.reload.status).to eq('pending')
      expect(ConnectMarket::Installments::Operation.count).to eq(1)
    end

    it 'raises busy and changes nothing when the gateway refuses to read the contract' do
      allow(client).to receive(:fetch).and_raise(ConnectMarket::Installments::Client::Refused, 'order not found')

      expect { gateway.create_payment_session(order: order.reload) }
        .to raise_error(Spree::Core::GatewayError, I18n.t('connect_market.installments.errors.busy'))
      expect(first.reload.status).to eq('pending')
    end

    it 'raises unavailable and keeps the session status when the gateway refuses the read on completion' do
      allow(client).to receive(:fetch).and_raise(ConnectMarket::Installments::Client::Refused, 'order not found')

      expect { gateway.complete_payment_session(payment_session: first) }
        .to raise_error(Spree::Core::GatewayError, I18n.t('connect_market.installments.errors.unavailable'))
      expect(first.reload.status).to eq('pending')
    end

    it 'refuses with already placed when the gateway completed the contract meanwhile' do
      client.set(first.external_id, state: 'completed')

      expect { gateway.create_payment_session(order: order.reload) }
        .to raise_error(Spree::Core::GatewayError, I18n.t('connect_market.installments.errors.already_placed'))
    end
  end

  describe 'canceling a paid contract' do
    it 'records a requested refund when the gateway answers pending' do
      session = gateway.create_payment_session(order: order)
      session.settle_payment!(captured: true)
      payment = session.reload.own_payment
      client.cancel_result = :pending

      result = gateway.cancel(session.external_id, payment, refund: true)

      expect(result).to be_success
      expect(result).to be_requested
      expect(payment.refunds.last.status).to eq('requested')
    end
  end

  describe 'the kind of contract' do
    let(:unavailable_text) { I18n.t('connect_market.installments.errors.unavailable') }
    let(:bnpl) do
      { program: 'bnpl', title: 'Без наценки', subtitle: '3 платежа',
        example: { plan_title: '3 месяца', down_payment: 0, markup: 0, total_amount: 50_000, schedule: [] } }
    end
    let(:murabaha) do
      { program: 'murabaha', title: 'С наценкой', subtitle: '6 платежей',
        example: { plan_title: '6 месяцев', down_payment: 0, markup: 1000, total_amount: 51_000, schedule: [] } }
    end
    let(:creates) { client.calls.select { |call| call.first == :create } }

    before { client.programs_result = [bnpl, murabaha] }

    it 'opens the first offered kind when the buyer chose none' do
      session = gateway.create_payment_session(order: order)

      expect(session.installment_operation.program).to eq('bnpl')
      expect(creates.last[1][:program]).to eq('bnpl')
    end

    it 'opens the kind the buyer chose' do
      session = gateway.create_payment_session(order: order, external_data: { program: 'murabaha' })

      expect(session.installment_operation.program).to eq('murabaha')
    end

    it 'refuses a kind the gateway does not offer, and keeps the open contract' do
      open_session = gateway.create_payment_session(order: order)

      expect { gateway.create_payment_session(order: order, external_data: { program: 'loan' }) }
        .to raise_error(Spree::Core::GatewayError, unavailable_text)
      expect(open_session.reload.installment_operation.state).to eq('open')
      expect(creates.size).to eq(1)
    end

    it 'refuses when the gateway offers nothing' do
      client.programs_result = []

      expect { gateway.create_payment_session(order: order) }.to raise_error(Spree::Core::GatewayError, unavailable_text)
      expect(creates).to be_empty
    end

    it 'cancels the open contract when the buyer changes the kind' do
      first = gateway.create_payment_session(order: order)
      second = gateway.create_payment_session(order: order, external_data: { program: 'murabaha' })

      expect(first.reload.installment_operation.state).to eq('canceled')
      expect(second.installment_operation.program).to eq('murabaha')
    end

    it 'keeps a signed contract whatever kind was asked' do
      session = gateway.create_payment_session(order: order)
      client.set(session.external_id, state: 'signed')

      expect(gateway.create_payment_session(order: order, external_data: { program: 'murabaha' })).to eq(session)
      expect(creates.size).to eq(1)
    end

    it 'keeps the usable contract and closes the other open one' do
      usable = gateway.create_payment_session(order: order)
      remote = client.create({ amount_minor: 50_000, currency: 'RUB', expires_in: 1800 }, idempotency_key: 'old')
      stale = gateway.payment_session_class.create!(owner: order, payment_method: gateway, amount: order.total, currency: order.currency,
                                            status: 'pending', external_id: remote.id, customer: order.customer,
                                            expires_at: 30.minutes.from_now, external_data: {})
      ConnectMarket::Installments::Operation.create!(payment_session: stale, seller: account.seller, operation_id: remote.id,
                                                     fingerprint: 'old-fingerprint', state: 'open', program: 'bnpl')

      expect(gateway.create_payment_session(order: order)).to eq(usable)
      expect(client.calls.select { |call| call.first == :cancel }.map { |call| call[1] }).to eq([remote.id])
      expect(stale.reload.installment_operation.state).to eq('canceled')
      expect(usable.reload.installment_operation.state).to eq('open')
    end

    it 'refuses a change of kind on an open session' do
      session = gateway.create_payment_session(order: order)

      expect { gateway.update_payment_session(payment_session: session, external_data: { program: 'murabaha' }) }
        .to raise_error(Spree::Core::GatewayError)
    end

    it 'leaves no contract when the gateway refuses the kind, and the next kind opens' do
      client.create_refusal = ConnectMarket::Installments::Client::Refused.new('refused')

      expect { gateway.create_payment_session(order: order, external_data: { program: 'murabaha' }) }
        .to raise_error(Spree::Core::GatewayError, unavailable_text)
      client.create_refusal = nil
      session = gateway.create_payment_session(order: order, external_data: { program: 'bnpl' })

      expect(session.installment_operation.program).to eq('bnpl')
    end

    it 'keeps the cause of an outage, so the storefront can answer 503' do
      client.unavailable!

      expect { gateway.create_payment_session(order: order) }
        .to(raise_error(Spree::Core::GatewayError) { |error| expect(error.cause).to be_a(ConnectMarket::Installments::Client::Error) })
    end

    it 'places a murabaha contract at the order amount, with no amount mismatch from the markup' do
      session = gateway.create_payment_session(order: order, external_data: { program: 'murabaha' })
      client.set(session.external_id, state: 'completed')
      client.set_summary(session.external_id, partner_title: 'Партнёр', program: 'murabaha', plan_title: '6 месяцев',
                                              down_payment: 0, markup: 1000, regular_payment: 8500,
                                              last_due_date: '2027-06-22', total_amount: 51_000, schedule: [])

      ConnectMarket::Installments::Sync.call(session)

      operation = session.installment_operation.reload
      expect(creates.last[1][:amount_minor]).to eq((order.reload.total * 100).to_i)
      expect(operation.state).to eq('completed')
      expect(operation.attention).to be_nil
    end
  end

  describe 'payment settlement helpers' do
    it 'does not capture money on its own: capture only confirms the operation' do
      expect(gateway.capture(nil, 'fake-1').success?).to be(true)
    end
  end

  describe 'the return address of a site contract' do
    let(:site) { ConnectMarket::SellerSites::Provision.call(seller:, domain: 'shop.example.test', code: 'shop') }

    before do
      ConnectMarket::Installments::SiteRequest.create!(seller_site: site, key: 'key-1', token: 'token-1', order:)
    end

    def contract_return_url
      gateway.create_payment_session(order: order)
      client.calls.find { |call| call.first == :create }[1][:return_url]
    end

    it 'returns the buyer to the temporary address while the main domain has no DNS' do
      site.update!(temporary_domain: 'shop.tmp.example.test')

      expect(contract_return_url).to eq('https://shop.tmp.example.test/installment/result')
    end

    it 'returns the buyer to the main domain once the temporary address is removed' do
      site.update!(temporary_domain: 'shop.tmp.example.test')
      site.update!(temporary_domain: nil)

      expect(contract_return_url).to eq('https://shop.example.test/installment/result')
    end
  end
end
