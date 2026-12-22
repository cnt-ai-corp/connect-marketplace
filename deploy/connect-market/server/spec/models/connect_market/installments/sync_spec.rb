require 'rails_helper'

RSpec.describe ConnectMarket::Installments::Sync do
  let!(:store) { create(:store, default: true).tap { |shop| create(:market, store: shop, currency: 'RUB') } }
  let(:seller) { create(:seller, :approved, store:) }
  let(:category) { create(:category, name: 'Phones') }
  let(:product) { create(:product, store:, seller:, categories: [category]).tap { |item| item.default_variant.set_price('RUB', BigDecimal('500')) } }
  let(:client) { FakeInstallmentsClient.new }
  let(:order) { create(:order_with_line_items, store:, currency: 'RUB', line_items_price: BigDecimal('500'), variants: [product.default_variant]) }
  let(:gateway) do
    ConnectMarket::Installments::Gateway.create!(store:, name: 'Рассрочка', active: false,
                                                 storefront_visible: true, capture_method: 'manual')
  end
  let(:session) { gateway.create_payment_session(order: order) }
  let(:operation_id) { session.external_id }
  let(:hold_calls) { [] }
  let(:unwind_calls) { [] }

  before do
    @audience_mode = ConnectMarket::Installments::Audience.mode
    ConnectMarket::Installments::Audience.mode = 'live'
    ENV['CONNECT_STOREFRONT_URL'] = 'https://market.example'
    ConnectMarket::Installments::Client.adapter = client
    calls = hold_calls
    stub_const('ConnectMarket::Installments::Hold', Class.new { define_singleton_method(:extend) { |session, **| calls << session; true } })
    unwinds = unwind_calls
    stub_const('ConnectMarket::Installments::Unwind', Class.new { define_singleton_method(:call) { |session, reason:| unwinds << [session, reason] } })
    ConnectMarket::Installments::Account.create!(seller:, merchant_id: "merchant-#{SecureRandom.hex(6)}", status: 'approved', enabled: true)
    ConnectMarket::Installments::CategoryCode.create!(category:, code: 'electronics')
    session
  end

  after do
    ConnectMarket::Installments::Client.adapter = nil
    ConnectMarket::Installments::Audience.mode = @audience_mode
    ENV.delete('CONNECT_STOREFRONT_URL')
  end

  def sync!(state)
    client.set(operation_id, state:)
    described_class.call(session)
    session.reload
  end

  it 'does nothing while the buyer has not signed' do
    sync!('open')
    expect(session.status).to eq('pending')
  end

  it 'moves to processing and extends the hold once signed' do
    sync!('signed')
    expect(session.status).to eq('processing')
    expect(hold_calls).to include(session)
  end

  it 'fails the session when declined and releases the reservation' do
    expect(Spree::StockReservation).to receive(:withdraw).and_call_original
    sync!('declined')
    expect(session.status).to eq('failed')
  end

  it 'expires the session' do
    sync!('expired')
    expect(session.status).to eq('expired')
  end

  it 'cancels the session when the operation is canceled' do
    sync!('canceled')
    expect(session.status).to eq('canceled')
  end

  it 'keeps an unknown state as review, and does not place the order' do
    sync!('frozen-state')
    expect(ConnectMarket::Installments::Operation.find_by!(operation_id:).state).to eq('review')
    expect(order.reload.completed?).to be(false)
  end

  it 'raises Unavailable so the job can retry when the gateway is down' do
    client.unavailable!
    expect { described_class.call(session) }.to raise_error(ConnectMarket::Installments::Client::Unavailable)
  end

  it 'still raises Refused, for the callers that answer the buyer themselves' do
    client.refuse_fetch!
    expect { described_class.call(session) }.to raise_error(ConnectMarket::Installments::Client::Refused)
  end

  it 'does nothing for a session without an operation' do
    session.installment_operation&.destroy!
    expect { described_class.call(session.reload) }.not_to raise_error
    expect(client.calls.map(&:first)).not_to include(:fetch)
  end

  it 'places the order once when completed is delivered twice, with one payment' do
    sync!('completed')
    sync!('completed')

    expect(order.reload.completed?).to be(true)
    expect(Spree::Payment.where(response_code: operation_id).count).to eq(1)
  end

  it 'takes the payment as authorized, not paid' do
    sync!('completed')
    expect(Spree::Payment.find_by!(response_code: operation_id).status).not_to eq('completed')
  end

  it 'does not place the order when the amount differs from the session' do
    client.set(operation_id, state: 'completed', amount_minor: 1)
    described_class.call(session)

    expect(order.reload.completed?).to be(false)
    expect(session.installment_operation.reload.attention).to eq('amount_mismatch')
  end

  it 'unwinds the contract when the order is placed and this session holds no payment' do
    sync!('completed')
    Spree::Payment.where(response_code: operation_id).delete_all

    sync!('completed')
    expect(unwind_calls).to eq([[session, :paid_otherwise]])
  end

  it 'keeps the operation blocked and holds the stock when the order cannot be placed' do
    order.line_items.destroy_all

    sync!('completed')

    expect(order.reload.completed?).to be(false)
    expect(session.installment_operation.reload.blocked_at).to be_present
    expect(hold_calls).to include(session)
  end

  it 'does not release the reservation of a newer contract when an old one is canceled late' do
    order.line_items.first.update!(quantity: 2)
    order.reload.recalculate_totals!
    newer = gateway.create_payment_session(order: order.reload)
    expect(newer.id).not_to eq(session.id)

    client.set(operation_id, state: 'canceled')
    expect(Spree::StockReservation).not_to receive(:withdraw)

    described_class.call(session.reload)
  end

  it 'places a signed contract even after the seller account was switched off' do
    client.set(operation_id, state: 'signed')
    described_class.call(session)
    ConnectMarket::Installments::Account.find_by!(seller:).update!(enabled: false)

    sync!('completed')
    expect(order.reload.completed?).to be(true)
  end

  it 'never moves a completed session back to processing on a later review state' do
    session.update_columns(status: 'completed')

    expect { sync!('review') }.not_to raise_error
    expect(session.status).to eq('completed')
  end

  it 'moves a requested void to void_succeeded when the contract has expired' do
    payment = create(:payment, order:, payment_method: gateway, response_code: operation_id,
                               amount: session.amount, status: 'requested')

    sync!('expired')
    expect(payment.reload.status).to eq('void')
  end

  it 'changes nothing when an expired contract is synced again' do
    payment = create(:payment, order:, payment_method: gateway, response_code: operation_id,
                               amount: session.amount, status: 'requested')
    calls = 0
    allow(Spree::Payments::HandleModificationWebhook).to receive(:call).and_wrap_original do |original, **arguments|
      calls += 1
      original.call(**arguments)
    end

    sync!('expired')
    sync!('expired')

    expect(calls).to eq(1)
    expect(payment.reload.status).to eq('void')
  end

  it 'moves a requested void to void_succeeded when the operation is canceled' do
    payment = create(:payment, order:, payment_method: gateway, response_code: operation_id,
                               amount: session.amount, status: 'requested')

    sync!('canceled')
    expect(payment.reload.status).to eq('void')
  end

  describe 'the QR link' do
    around do |example|
      ENV['CONNECT_INSTALLMENTS_QR'] = '1'
      example.run
    ensure
      ENV.delete('CONNECT_INSTALLMENTS_QR')
    end

    it 'adds the QR link while the contract is open, and removes it once the gateway drops it' do
      client.set(operation_id, state: 'open', qr_url: 'https://qr.example.test/x')
      described_class.call(session)
      expect(session.reload.external_data).to include('qr_url' => 'https://qr.example.test/x', 'redirect_url' => anything)

      client.set(operation_id, state: 'open', qr_url: nil)
      described_class.call(session)
      expect(session.reload.external_data.keys).not_to include('qr_url')
    end

    it 'does not write the session when the QR data is unchanged' do
      client.set(operation_id, state: 'open', qr_url: 'https://qr.example.test/x')
      described_class.call(session)

      expect(session).not_to receive(:update!)
      described_class.call(session)
    end
  end
end
