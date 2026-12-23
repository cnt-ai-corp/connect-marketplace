require 'rails_helper'
require 'spree/api/testing_support/v3/base'

RSpec.describe 'Installments from a seller site' do
  let!(:store) { create(:store, default: true, default_currency: 'RUB', supported_currencies: 'RUB') }
  let(:seller) { create(:seller, :approved, store: store, name: 'MOVLAEV') }
  let(:seller_user) { create(:admin_user, :without_admin_role).tap { |user| seller.add_user(user) } }
  let(:seller_token) { Spree::Api::V3::TestingSupport.generate_jwt(seller_user, audience: Spree::Api::V3::JwtAuthentication::JWT_AUDIENCE_SELLER) }
  let(:seller_headers) { { 'Authorization' => "Bearer #{seller_token}", 'X-Spree-Seller-Id' => seller.prefixed_id } }
  let(:site) { ConnectMarket::SellerSites::Provision.call(seller: seller, domain: 'movlaev.example.test', code: 'movlaev') }
  let(:key) { create(:api_key, :publishable, store: store, channel: site.channel) }
  let!(:stock_location) { create(:stock_location, seller: seller, default: true, backorderable_default: false) }
  let(:category) { create(:category, name: 'Phones') }
  let(:product) { create(:product, store: store, seller: seller, price: 1000, currency: 'RUB', categories: [category]) }
  let(:variant) { product.default_variant }
  let(:stock_level) { stock_location.stock_level_or_create(variant) }
  let(:client) { FakeInstallmentsClient.new }
  let(:contact) { { name: 'Анна Смирнова', phone: '+7 (900) 000-00-00', address: 'Москва, ул. Ленина, 1', comment: '' } }
  let!(:gateway) do
    ConnectMarket::Installments::Gateway.create!(store: store, name: 'Рассрочка', active: false,
                                                 storefront_visible: true, capture_method: 'manual')
  end
  let!(:account) do
    ConnectMarket::Installments::Account.create!(seller: seller, merchant_id: 'merchant-1', status: 'approved', enabled: true)
  end
  let!(:coding) { ConnectMarket::Installments::CategoryCode.create!(category: category, code: 'electronics') }

  before do |example|
    @audience_mode = ConnectMarket::Installments::Audience.mode
    ConnectMarket::Installments::Audience.mode = 'live'
    ConnectMarket::Installments::Client.adapter = client
    unless example.metadata[:real_hold]
      stub_const('ConnectMarket::Installments::Hold', Class.new { def self.extend(_session, **) = true })
    end
    site.channel.add_products([product.id])
    stock_level.adjust_count_on_hand(10)
  end

  after do
    ConnectMarket::Installments::Client.adapter = nil
    ConnectMarket::Installments::Audience.mode = @audience_mode
    ENV.delete('CONNECT_INSTALLMENTS_TEST_CODE')
    ENV.delete('CONNECT_INSTALLMENTS_QR')
  end

  def body(**overrides)
    { key: SecureRandom.uuid, items: [{ variant_id: variant.prefixed_id, quantity: 1 }], contact: contact }.merge(overrides)
  end

  def store_headers(api_key, extra = {})
    { 'x-spree-api-key' => api_key.token }.merge(extra)
  end

  def start_installment(payload = body, api_key: key, headers: {})
    post '/api/v3/store/connect/installments', params: payload.to_json,
                                               headers: store_headers(api_key, { 'Content-Type' => 'application/json' }.merge(headers))
  end

  def get_status(token, api_key: key)
    get "/api/v3/store/connect/installments/#{token}", headers: store_headers(api_key)
  end

  def token_from_response
    JSON.parse(response.body).dig('data', 'token')
  end

  def installment_for(token)
    ConnectMarket::Installments::SiteRequest.find_by!(token: token)
  end

  def expect_nothing_left
    expect(ConnectMarket::Installments::SiteRequest.count).to eq(0)
    expect(ConnectMarket::Installments::Operation.count).to eq(0)
    expect(Spree::PaymentSession.count).to eq(0)
    expect(Spree::Order.where(channel: site.channel).count).to eq(0)
  end

  describe 'POST /api/v3/store/connect/installments' do
    it 'starts a contract and keeps the draft out of the seller\'s orders until it is paid' do
      start_installment(body(contact: contact.merge(name: "Анна\u0007 Смирнова")))

      expect(response).to have_http_status(:created)
      data = JSON.parse(response.body)['data']
      expect(data.keys).to match_array(%w[token redirect_url qr_url total currency status])
      expect(data['status']).to eq('waiting')
      expect(data['redirect_url']).to start_with('https://gateway.test/')
      expect(data['currency']).to eq('RUB')

      order = installment_for(data['token']).order
      expect(order.completed?).to be(false)
      get '/api/v3/seller/orders', headers: seller_headers
      expect(JSON.parse(response.body)['data'].map { |row| row['id'] }).not_to include(order.prefixed_id)
      expect(order.line_items.first.price).to eq(BigDecimal('1000'))
      expect(order.customer_note).to eq(
        'Сайт movlaev.example.test, рассрочка. Имя: Анна Смирнова. Телефон: +79000000000. ' \
        'Адрес: Москва, ул. Ленина, 1. Комментарий: —'
      )
    end

    it 'gives the same contract back for the same key and cart' do
      payload = body
      start_installment(payload)
      first = JSON.parse(response.body)['data']

      start_installment(payload)

      expect(response).to have_http_status(:created)
      expect(JSON.parse(response.body)['data']).to eq(first)
      expect(ConnectMarket::Installments::Operation.count).to eq(1)
      expect(client.calls.count { |call| call.first == :create }).to eq(1)
    end

    it 'refuses a used key for another cart' do
      payload = body
      start_installment(payload)

      start_installment(payload.merge(items: [{ variant_id: variant.prefixed_id, quantity: 2 }]))

      expect(response).to have_http_status(:unprocessable_content)
    end

    it 'takes the new phone into the order note on a retry with the same key, keeping one contract' do
      payload = body
      start_installment(payload)
      token = token_from_response
      order = installment_for(token).order

      start_installment(payload.merge(contact: contact.merge(phone: '+7 (911) 111-11-11')))

      expect(response).to have_http_status(:created)
      expect(token_from_response).to eq(token)
      expect(order.reload.customer_note).to include('Телефон: +79111111111')
      expect(ConnectMarket::Installments::Operation.count).to eq(1)
      expect(Spree::Order.where(channel: site.channel).count).to eq(1)
    end

    it 'keeps the note of a contract that is already placed when the key comes back with another phone' do
      payload = body
      start_installment(payload)
      installment = installment_for(token_from_response)
      client.set(installment.operation.operation_id, state: 'completed')
      get_status(installment.token)
      note = installment.reload.order.customer_note

      start_installment(payload.merge(contact: contact.merge(phone: '+7 (911) 111-11-11')))

      expect(response).to have_http_status(:created)
      expect(installment.reload.order.customer_note).to eq(note)
    end

    it 'refuses a used key for another cart and leaves the note as it was' do
      payload = body
      start_installment(payload)
      order = installment_for(token_from_response).order
      note = order.reload.customer_note

      start_installment(payload.merge(items: [{ variant_id: variant.prefixed_id, quantity: 2 }],
                                      contact: contact.merge(phone: '+7 (911) 111-11-11')))

      expect(response).to have_http_status(:unprocessable_content)
      expect(order.reload.customer_note).to eq(note)
    end

    it 'answers 202 with an empty body while a request for the key is younger than two minutes and has no contract' do
      payload = body
      ConnectMarket::Installments::SiteRequest.create!(seller_site: site, key: payload[:key], token: SecureRandom.urlsafe_base64(32))

      start_installment(payload)

      expect(response).to have_http_status(:accepted)
      expect(JSON.parse(response.body)).to eq({})
    end

    it 'takes the price from the database, not from a price sent with the line' do
      start_installment(body(items: [{ variant_id: variant.prefixed_id, quantity: 1, price: '0.01' }]))

      expect(response).to have_http_status(:created)
      expect(installment_for(token_from_response).order.line_items.first.price).to eq(BigDecimal('1000'))
    end

    it 'refuses a product of another seller, a bad phone and a bad name, leaving nothing behind' do
      other_seller = create(:seller, :approved, store: store, name: 'Other')
      foreign = create(:product, store: store, seller: other_seller, price: 1000, currency: 'RUB')
      site.channel.add_products([foreign.id])

      start_installment(body(items: [{ variant_id: foreign.default_variant.prefixed_id, quantity: 1 }]))
      expect(response).to have_http_status(:unprocessable_content)
      expect_nothing_left

      start_installment(body(contact: contact.merge(phone: '12345')))
      expect(response).to have_http_status(:unprocessable_content)
      expect_nothing_left

      start_installment(body(contact: contact.merge(name: 'А')))
      expect(response).to have_http_status(:unprocessable_content)
      expect_nothing_left
    end

    it 'refuses when the stock hold fails, leaving nothing behind' do
      stub_const('ConnectMarket::Installments::Hold', Class.new { def self.extend(_session, **) = false })

      start_installment

      expect(response).to have_http_status(:unprocessable_content)
      expect_nothing_left
    end

    it 'refuses an installment the gateway has refused for good, leaving nothing behind' do
      client.create_refusal = ConnectMarket::Installments::Client::Refused.new('refused')

      start_installment

      expect(response).to have_http_status(:unprocessable_content)
      expect(JSON.parse(response.body)['error']['message']).to eq(
        I18n.t('connect_market.errors.site_installments.unavailable_for_order')
      )
      expect_nothing_left
    end

    it 'answers 503 when the gateway is down, leaving nothing behind' do
      client.unavailable!

      start_installment

      expect(response).to have_http_status(:service_unavailable)
      expect_nothing_left
    end

    it 'refuses a sixth installment for one phone within an hour' do
      allow(Rails).to receive(:cache).and_return(ActiveSupport::Cache::MemoryStore.new)

      5.times do
        start_installment
        expect(response).to have_http_status(:created)
      end
      start_installment

      expect(response).to have_http_status(:unprocessable_content)
    end

    it 'counts one phone written with +7, 7 or 8 as one number' do
      allow(Rails).to receive(:cache).and_return(ActiveSupport::Cache::MemoryStore.new)
      spellings = ['+7 (900) 000-00-00', '79000000000', '89000000000', '+7 900 000 00 00', '8 (900) 000-00-00']

      spellings.each do |phone|
        start_installment(body(contact: contact.merge(phone: phone)))
        expect(response).to have_http_status(:created)
      end
      start_installment(body(contact: contact.merge(phone: '+79000000000')))

      expect(response).to have_http_status(:unprocessable_content)
    end

    it 'refuses a site without installments' do
      account.update!(enabled: false)

      start_installment

      expect(response).to have_http_status(:unprocessable_content)
      expect_nothing_left
    end

    it 'does not change the contract when a WhatsApp order with the same products is placed' do
      start_installment
      installment = installment_for(token_from_response)
      draft = installment.order
      operation = installment.operation

      post '/api/v3/store/connect/orders',
           params: { reference: 'ABC123', messenger: 'whatsapp', items: [{ variant_id: variant.prefixed_id, quantity: 1 }] }.to_json,
           headers: store_headers(key, { 'Content-Type' => 'application/json' })

      expect(response).to have_http_status(:created)
      expect(operation.reload.state).to eq('open')
      expect(installment.reload.order).to eq(draft)
      expect(draft.reload.completed?).to be(false)
    end

    context 'when the site is in test mode' do
      before do
        ConnectMarket::Installments::Audience.mode = 'test'
        ENV['CONNECT_INSTALLMENTS_TEST_CODE'] = 'k' * 24
      end

      it 'refuses a buyer without the code and starts one with it' do
        start_installment
        expect(response).to have_http_status(:unprocessable_content)
        expect_nothing_left

        start_installment(headers: { 'X-Connect-Installments-Preview' => 'k' * 24 })
        expect(response).to have_http_status(:created)
      end
    end
  end

  describe 'replacing an earlier installment with replaces' do
    let(:old_key) { SecureRandom.uuid }

    def start_first
      start_installment(body(key: old_key))
      installment_for(token_from_response)
    end

    def start_replacing(**overrides)
      start_installment(body(replaces: [old_key], **overrides))
    end

    def creates
      client.calls.count { |call| call.first == :create }
    end

    it 'cancels the open contract at the gateway before it opens the new one' do
      old = start_first
      client.calls.clear

      start_replacing

      expect(response).to have_http_status(:created)
      kinds = client.calls.map(&:first)
      expect(kinds.index(:cancel)).to be < kinds.index(:create)
      expect(old.operation.reload.state).to eq('canceled')
      expect(old.reload.token).to be_present
    end

    it 'does not open the new contract while the cancel is unconfirmed, and opens it on a retry' do
      old = start_first
      allow(client).to receive(:cancel).and_raise(ConnectMarket::Installments::Client::Unavailable, 'gateway is down')

      start_replacing
      expect(response).to have_http_status(:service_unavailable)
      expect(creates).to eq(1)
      expect(ConnectMarket::Installments::SiteRequest.count).to eq(1)

      allow(client).to receive(:cancel).and_call_original
      start_replacing
      expect(response).to have_http_status(:created)
      expect(old.operation.reload.state).to eq('canceled')
    end

    it 'does not open the new contract while the earlier one is canceling, and opens it once it is open again' do
      old = start_first
      client.set(old.operation.operation_id, state: 'canceling')

      start_replacing
      expect(response).to have_http_status(:service_unavailable)
      expect(creates).to eq(1)

      client.set(old.operation.operation_id, state: 'open')
      start_replacing
      expect(response).to have_http_status(:created)
    end

    it 'refuses the new contract when the earlier one is signed, with the new text, and opens nothing' do
      old = start_first
      client.set(old.operation.operation_id, state: 'signed')

      start_replacing

      expect(response).to have_http_status(:unprocessable_content)
      expect(JSON.parse(response.body)['error']['message']).to eq(
        I18n.t('connect_market.errors.site_installments.previous_in_progress')
      )
      expect(creates).to eq(1)
    end

    it 'returns the earlier contract of the same cart while its first payment waits, and cancels nothing' do
      ENV['CONNECT_INSTALLMENTS_QR'] = '1'
      old = start_first
      client.set(old.operation.operation_id, state: 'signed', awaiting_customer: true,
                 down_payment: ConnectMarket::Installments::Client::DownPayment.new(
                   amount_minor: 250_000, state: 'awaiting', expires_at: 3.days.from_now, claimed_at: nil, seller_url: nil
                 ))
      client.calls.clear

      start_replacing

      expect(response).to have_http_status(:created)
      expect(token_from_response).to eq(old.reload.token)
      expect(client.calls.map(&:first)).not_to include(:cancel)
      expect(creates).to eq(0)
    end

    it 'answers a repeated start with the same contract while the earlier one waits for its first payment' do
      ENV['CONNECT_INSTALLMENTS_QR'] = '1'
      old = start_first
      client.set(old.operation.operation_id, state: 'signed', awaiting_customer: true,
                 down_payment: ConnectMarket::Installments::Client::DownPayment.new(
                   amount_minor: 250_000, state: 'awaiting', expires_at: 3.days.from_now, claimed_at: nil, seller_url: nil
                 ))
      retry_key = SecureRandom.uuid

      2.times do
        start_installment(body(key: retry_key, replaces: [old_key]))
        expect(response).to have_http_status(:created)
        expect(token_from_response).to eq(old.reload.token)
      end

      expect(creates).to eq(1)
      expect(client.calls.map(&:first)).not_to include(:cancel)
    end

    it 'refuses a different cart while the earlier contract waits for its first payment, and cancels nothing' do
      ENV['CONNECT_INSTALLMENTS_QR'] = '1'
      old = start_first
      client.set(old.operation.operation_id, state: 'signed', awaiting_customer: true,
                 down_payment: ConnectMarket::Installments::Client::DownPayment.new(
                   amount_minor: 250_000, state: 'awaiting', expires_at: 3.days.from_now, claimed_at: nil, seller_url: nil
                 ))
      client.calls.clear

      start_installment(body(replaces: [old_key], items: [{ variant_id: variant.prefixed_id, quantity: 2 }]))

      expect(response).to have_http_status(:unprocessable_content)
      expect(JSON.parse(response.body)['error']['message']).to eq(
        I18n.t('connect_market.errors.site_installments.previous_in_progress')
      )
      expect(client.calls.map(&:first)).not_to include(:cancel)
    end

    %w[expired declined canceled].each do |state|
      it "opens the new contract without a cancel request when the earlier one is #{state}" do
        old = start_first
        client.set(old.operation.operation_id, state: state)
        client.calls.clear

        start_replacing

        expect(response).to have_http_status(:created)
        expect(client.calls.map(&:first)).not_to include(:cancel)
      end
    end

    it 'cancels an earlier contract that is signed and waits for the buyer, then opens the new one' do
      ENV['CONNECT_INSTALLMENTS_QR'] = '1'
      old = start_first
      client.set(old.operation.operation_id, state: 'signed', awaiting_customer: true)
      client.calls.clear

      start_replacing

      expect(response).to have_http_status(:created)
      kinds = client.calls.map(&:first)
      expect(kinds.index(:cancel)).to be < kinds.index(:create)
      expect(old.operation.reload.state).to eq('canceled')
      expect(ConnectMarket::Installments::SiteRequest.count).to eq(2)
    end

    it 'refuses the new contract when the earlier one is signed and does not wait for the buyer' do
      ENV['CONNECT_INSTALLMENTS_QR'] = '1'
      old = start_first
      client.set(old.operation.operation_id, state: 'signed', awaiting_customer: false)

      start_replacing

      expect(response).to have_http_status(:unprocessable_content)
      expect(creates).to eq(1)
      expect(old.operation.reload.state).to eq('signed')
    end

    it 'answers 202 and opens nothing while the earlier request is still being placed' do
      prior = SecureRandom.uuid
      ConnectMarket::Installments::SiteRequest.create!(seller_site: site, key: prior, token: SecureRandom.urlsafe_base64(32))

      start_installment(body(replaces: [prior]))

      expect(response).to have_http_status(:accepted)
      expect(ConnectMarket::Installments::SiteRequest.count).to eq(1)
      expect(client.calls).to be_empty
    end

    it 'skips a key that belongs to another site and leaves that contract alone' do
      other_seller = create(:seller, :approved, store: store, name: 'Other')
      other_site = ConnectMarket::SellerSites::Provision.call(seller: other_seller, domain: 'other.example.test', code: 'other')
      foreign_key = SecureRandom.uuid
      foreign = ConnectMarket::Installments::Operation.create!(operation_id: 'fake-foreign', fingerprint: 'f',
                                                               state: 'open', seller: other_seller)
      ConnectMarket::Installments::SiteRequest.create!(seller_site: other_site, key: foreign_key,
                                                       token: SecureRandom.urlsafe_base64(32), operation: foreign)

      start_installment(body(replaces: [foreign_key]))

      expect(response).to have_http_status(:created)
      expect(client.calls.map(&:first) & %i[cancel fetch]).to be_empty
      expect(foreign.reload.state).to eq('open')
    end

    it 'opens the new contract when the earlier one was expired a day ago and its draft has been removed' do
      old = start_first
      client.set(old.operation.operation_id, state: 'expired')
      get_status(old.token)
      old.operation.update_columns(updated_at: 2.days.ago)
      ConnectMarket::Installments::ReconcileJob.perform_now
      expect(old.operation.reload.payment_session).to be_nil
      client.calls.clear

      start_replacing

      expect(response).to have_http_status(:created)
      expect(client.calls.map(&:first)).not_to include(:cancel)
    end

    it 'does not cancel the earlier contract when the new one is over the phone limit' do
      allow(Rails).to receive(:cache).and_return(ActiveSupport::Cache::MemoryStore.new)
      old = start_first
      4.times do
        start_installment
        expect(response).to have_http_status(:created)
      end
      client.calls.clear

      start_replacing

      expect(response).to have_http_status(:unprocessable_content)
      expect(JSON.parse(response.body)['error']['message']).to eq(
        I18n.t('connect_market.errors.site_installments.phone_limit')
      )
      expect(client.calls.map(&:first)).not_to include(:cancel)
      expect(old.operation.reload.state).to eq('open')
    end

    it 'opens the new contract at once when the earlier one held the last unit of stock', real_hold: true do
      stock_level.adjust_count_on_hand(-9)
      old = start_first

      start_replacing

      expect(response).to have_http_status(:created)
      expect(old.operation.reload.state).to eq('canceled')
    end

    it 'refuses replaces that is not a list of keys, or has more than ten, or names the key itself' do
      invalid = [
        'not-a-list', { 'a' => '1' }, ['not-a-uuid'], Array.new(11) { SecureRandom.uuid }
      ]

      invalid.each do |bad|
        start_installment(body(replaces: bad))

        expect(response).to have_http_status(:unprocessable_content)
      end
      k = SecureRandom.uuid
      start_installment(body(key: k, replaces: [k]))
      expect(response).to have_http_status(:unprocessable_content)
      expect_nothing_left
    end
  end

  describe 'a contract that was paid before the buyer saw the result' do
    let(:old_key) { SecureRandom.uuid }

    def kind(name)
      { program: name, title: name, subtitle: '', example: { plan_title: '3', down_payment: 0, markup: 0, total_amount: 1000, schedule: [] } }
    end

    def creates
      client.calls.count { |call| call.first == :create }
    end

    def pay_first(**overrides)
      start_installment(body(key: old_key, **overrides))
      old = installment_for(token_from_response)
      client.set(old.operation.operation_id, state: 'completed')
      get_status(old.token)
      old
    end

    def start_replacing(**overrides)
      start_installment(body(replaces: [old_key], **overrides))
    end

    before { client.programs_result = [kind('bnpl'), kind('murabaha')] }

    it 'gives back the paid contract for the same cart, with its token and status completed, and opens nothing' do
      old = pay_first
      client.calls.clear

      start_replacing

      expect(response).to have_http_status(:created)
      data = JSON.parse(response.body)['data']
      expect(data['token']).to eq(old.token)
      expect(data['status']).to eq('completed')
      expect(creates).to eq(0)
      expect(client.calls.map(&:first)).not_to include(:cancel)
      expect(ConnectMarket::Installments::SiteRequest.count).to eq(1)
      expect(ConnectMarket::Installments::Operation.count).to eq(1)
      expect(Spree::Order.where(channel: site.channel).count).to eq(1)
    end

    it 'opens a new contract when the paid one was for another quantity' do
      old = pay_first
      client.calls.clear

      start_replacing(items: [{ variant_id: variant.prefixed_id, quantity: 2 }])

      expect(response).to have_http_status(:created)
      expect(token_from_response).not_to eq(old.token)
      expect(creates).to eq(1)
    end

    it 'opens a new contract when the paid one was for another kind' do
      old = pay_first(program: 'bnpl')
      client.calls.clear

      start_replacing(program: 'murabaha')

      expect(response).to have_http_status(:created)
      expect(token_from_response).not_to eq(old.token)
      expect(creates).to eq(1)
    end

    it 'opens a new contract for the same cart when the paid one is not in replaces' do
      pay_first
      start_installment

      expect(response).to have_http_status(:created)
      expect(creates).to eq(2)
      expect(Spree::Order.where(channel: site.channel).count).to eq(2)
    end

    it 'gives an old tab the paid contract for the same key, with no second order' do
      old = pay_first
      client.calls.clear

      start_installment(body(key: old_key))

      expect(response).to have_http_status(:created)
      data = JSON.parse(response.body)['data']
      expect(data['token']).to eq(old.token)
      expect(data['status']).to eq('completed')
      expect(creates).to eq(0)
      expect(Spree::Order.where(channel: site.channel).count).to eq(1)
    end

    it 'gives two buyers with the same cart and different keys their own contracts' do
      start_installment
      first_token = token_from_response
      start_installment(body(contact: contact.merge(phone: '+7 (911) 222-22-22')))

      expect(token_from_response).not_to eq(first_token)
      expect(ConnectMarket::Installments::Operation.count).to eq(2)
      expect(Spree::Order.where(channel: site.channel).count).to eq(2)
    end

    it 'gives back the paid contract when the phone limit is used up, not 422' do
      allow(Rails).to receive(:cache).and_return(ActiveSupport::Cache::MemoryStore.new)
      old = pay_first
      4.times do
        start_installment
        expect(response).to have_http_status(:created)
      end

      start_replacing

      expect(response).to have_http_status(:created)
      expect(token_from_response).to eq(old.token)
    end

    it 'answers 503 and opens nothing when the gateway cannot be read for the paid contract' do
      pay_first
      allow(client).to receive(:fetch).and_raise(ConnectMarket::Installments::Client::Unavailable, 'gateway is down')

      start_replacing

      expect(response).to have_http_status(:service_unavailable)
      expect(creates).to eq(1)
      expect(ConnectMarket::Installments::SiteRequest.count).to eq(1)
    end
  end

  describe 'GET /api/v3/store/connect/installments/:token' do
    it 'shows the status by token and nothing about the buyer' do
      start_installment
      token = token_from_response

      get_status(token)

      expect(response).to have_http_status(:ok)
      data = JSON.parse(response.body)['data']
      expect(data.keys).to match_array(%w[status order_number total currency program continue_url summary
                                          expired awaiting_customer qr_url returned down_payment])
      expect(data['status']).to eq('waiting')
      expect(data['order_number']).to be_nil
      expect(response.body).not_to include('Анна', '79000000000', 'Ленина')
    end

    it 'answers the last known state when the gateway refuses the read, and reports it without buyer data' do
      start_installment
      token = token_from_response
      refused = ConnectMarket::Installments::Client::Refused.new('key revoked for +79000000000')
      allow(ConnectMarket::Installments::Sync).to receive(:call).and_raise(refused)
      expect(Rails.error).to receive(:report).with(
        kind_of(ConnectMarket::Installments::Client::Error), hash_including(handled: true)
      ) do |reported, **|
        expect(reported.message).not_to include('79000000000')
      end

      get_status(token)

      expect(response).to have_http_status(:ok)
      expect(JSON.parse(response.body)['data']['status']).to eq('waiting')
    end

    it 'reads the gateway once for two polls after a refusal, and reports the refusal once' do
      start_installment
      token = token_from_response
      client.calls.clear
      client.refuse_fetch!
      expect(Rails.error).to receive(:report).once.with(
        kind_of(ConnectMarket::Installments::Client::Error), hash_including(handled: true)
      )

      get_status(token)
      first = JSON.parse(response.body)['data']
      get_status(token)
      second = JSON.parse(response.body)['data']

      expect(response).to have_http_status(:ok)
      expect(second).to eq(first)
      expect(second['status']).to eq('waiting')
      expect(client.calls.count { |call| call.first == :fetch }).to eq(1)
    end

    it 'places the order for the seller, with the contact in its note, once the contract is paid' do
      start_installment
      token = token_from_response
      installment = installment_for(token)
      client.set(installment.operation.operation_id, state: 'completed')

      get_status(token)

      data = JSON.parse(response.body)['data']
      order = installment.reload.order
      expect(data['status']).to eq('completed')
      expect(order.completed?).to be(true)
      expect(order.seller).to eq(seller)
      expect(data['order_number']).to eq(order.number)
      expect(order.customer_note).to include('Анна Смирнова', '+79000000000')

      get '/api/v3/seller/orders', headers: seller_headers
      listed = JSON.parse(response.body)['data'].find { |row| row['id'] == order.prefixed_id }
      expect(listed['customer_note']).to include('Анна Смирнова', '+79000000000')
    end

    it 'answers a foreign token and an unknown one with the same 404' do
      start_installment
      token = token_from_response
      other_seller = create(:seller, :approved, store: store, name: 'Other')
      other_site = ConnectMarket::SellerSites::Provision.call(seller: other_seller, domain: 'other.example.test', code: 'other')
      other_key = create(:api_key, :publishable, store: store, channel: other_site.channel)

      get_status(token, api_key: other_key)
      foreign_body = response.body
      get_status(SecureRandom.urlsafe_base64(32), api_key: key)

      expect(response).to have_http_status(:not_found)
      expect(foreign_body).to eq(response.body)
      expect(response.status).to eq(404)
    end
  end

  describe 'POST /api/v3/store/connect/installments/programs' do
    def programs(items: [{ variant_id: variant.prefixed_id, quantity: 1 }])
      post '/api/v3/store/connect/installments/programs', params: { items: items }.to_json,
                                                          headers: store_headers(key, { 'Content-Type' => 'application/json' })
    end

    it 'shows the kinds the gateway offers for these lines, and orders nothing' do
      programs

      expect(response).to have_http_status(:ok)
      expect(JSON.parse(response.body)['data'].map { |row| row['program'] }).to eq(%w[bnpl])
      expect(client.program_calls.last).to include(shipping_minor: 0, discount_minor: 0, merchant_id: 'merchant-1')
      expect_nothing_left
    end

    it 'answers an empty list when the gateway offers nothing' do
      client.programs_result = []
      programs

      expect(response).to have_http_status(:ok)
      expect(JSON.parse(response.body)['data']).to eq([])
    end

    it 'answers 503 with a retry code when the gateway cannot be reached, and lists again once it is back' do
      client.unavailable!
      programs

      expect(response).to have_http_status(:service_unavailable)
      expect(JSON.parse(response.body)['error']['code']).to eq('gateway_error')

      ConnectMarket::Installments::Client.adapter = FakeInstallmentsClient.new
      programs

      expect(response).to have_http_status(:ok)
      expect(JSON.parse(response.body)['data'].map { |row| row['program'] }).to eq(%w[bnpl])
    end

    it 'refuses a product that is not sold on this site' do
      other = create(:product, store: store, seller: create(:seller, :approved, store: store, name: 'Other'), price: 10)
      programs(items: [{ variant_id: other.default_variant.prefixed_id, quantity: 1 }])

      expect(response).to have_http_status(:unprocessable_content)
    end
  end

  describe 'the contract on the site: kind, continue link and summary' do
    def kind(name)
      { program: name, title: name, subtitle: '', example: { plan_title: '3', down_payment: 0, markup: 0, total_amount: 1000, schedule: [] } }
    end

    before { client.programs_result = [kind('bnpl'), kind('murabaha')] }

    it 'opens the kind the buyer chose and shows it with the continue link while the contract is open' do
      start_installment(body(program: 'murabaha'))
      get_status(token_from_response)
      data = JSON.parse(response.body)['data']

      expect(data['program']).to eq('murabaha')
      expect(data['continue_url']).to start_with('https://gateway.test/')
      expect(data['summary']).to be_nil
    end

    it 'shows the summary and no continue link once the contract is completed' do
      start_installment(body(program: 'murabaha'))
      token = token_from_response
      operation_id = installment_for(token).operation.operation_id
      client.set(operation_id, state: 'completed')
      client.set_summary(operation_id, partner_title: 'Партнёр', program: 'murabaha', plan_title: '3', down_payment: 0,
                                       markup: 0, regular_payment: 1000, last_due_date: '2027-03-22', total_amount: 1000,
                                       schedule: [])
      get_status(token)
      data = JSON.parse(response.body)['data']

      expect(data['continue_url']).to be_nil
      expect(data['summary']).to include('partner_title' => 'Партнёр', 'total_amount' => 1000)
    end

    it 'shows no summary and no error when the summary cannot be read' do
      start_installment(body(program: 'bnpl'))
      token = token_from_response
      installment_for(token).operation.update!(state: 'completed')
      client.unavailable!
      get_status(token)

      expect(response).to have_http_status(:ok)
      expect(JSON.parse(response.body)['data']['summary']).to be_nil
    end

    it 'hides the continue link once the time of the contract has run out' do
      start_installment(body(program: 'bnpl'))
      token = token_from_response
      installment_for(token).operation.payment_session.update!(expires_at: 1.minute.ago)
      get_status(token)

      expect(JSON.parse(response.body)['data']['continue_url']).to be_nil
    end

    it 'refuses a kind the gateway does not offer, and leaves nothing behind' do
      start_installment(body(program: 'loan'))

      expect(response).to have_http_status(:unprocessable_content)
      expect_nothing_left
    end
  end

  describe 'the QR link, the waiting flag and an expired contract' do
    def gateway_says(state:, **attributes)
      start_installment(body(program: 'bnpl'))
      installment = installment_for(token_from_response)
      client.set(installment.operation.operation_id, state:, **attributes)
      installment
    end

    def status_data(installment)
      get_status(installment.token)
      JSON.parse(response.body)['data']
    end

    let(:qr_link) { 'https://qr.example.test/or_1' }

    it 'shows no QR link and no waiting flag while the feature is off' do
      installment = gateway_says(state: 'open', qr_url: qr_link, awaiting_customer: true)

      expect(status_data(installment)).to include('qr_url' => nil, 'awaiting_customer' => false, 'expired' => false)
    end

    it 'shows the gateway QR link next to its own continue link while the contract is open' do
      ENV['CONNECT_INSTALLMENTS_QR'] = '1'
      installment = gateway_says(state: 'open', qr_url: qr_link)
      data = status_data(installment)

      expect(data['qr_url']).to eq(qr_link)
      expect(data['continue_url']).to start_with('https://gateway.test/')
      expect(data['continue_url']).not_to eq(data['qr_url'])
    end

    it 'shows no QR link and no continue link once the time of the session has run out' do
      ENV['CONNECT_INSTALLMENTS_QR'] = '1'
      installment = gateway_says(state: 'open', qr_url: qr_link)
      installment.operation.payment_session.update!(expires_at: 1.minute.ago)
      data = status_data(installment)

      expect(data['qr_url']).to be_nil
      expect(data['continue_url']).to be_nil
    end

    it 'gives the QR link at the start while the feature is on, and null while it is off' do
      original = client.method(:create)
      allow(client).to receive(:create) do |request, idempotency_key:|
        original.call(request, idempotency_key:).with(qr_url: qr_link)
      end

      start_installment(body(program: 'bnpl'))
      expect(JSON.parse(response.body).dig('data', 'qr_url')).to be_nil

      ENV['CONNECT_INSTALLMENTS_QR'] = '1'
      start_installment(body(program: 'bnpl'))
      expect(JSON.parse(response.body).dig('data', 'qr_url')).to eq(qr_link)
    end

    it 'shows a returned purchase as completed, with its order number and the returned flag' do
      start_installment
      installment = installment_for(token_from_response)
      client.set(installment.operation.operation_id, state: 'completed')
      get_status(installment.token)
      expect(installment.reload.order&.completed?).to be(true)

      installment.operation.update_columns(state: 'returned', last_checked_at: Time.current)
      data = status_data(installment)

      expect(data).to include('status' => 'completed', 'returned' => true, 'order_number' => installment.order.number)
    end

    it 'shows no QR link when the gateway sends a plain http link' do
      ENV['CONNECT_INSTALLMENTS_QR'] = '1'
      installment = gateway_says(state: 'open', qr_url: 'http://qr.example.test/or_1')
      data = status_data(installment)

      expect(data['qr_url']).to be_nil
      expect(data['continue_url']).to start_with('https://gateway.test/')
    end

    it 'reports an expired contract as declined, with the expired flag' do
      installment = gateway_says(state: 'expired')

      expect(status_data(installment)).to include('status' => 'declined', 'expired' => true)
    end

    it 'shows a signed contract that waits for the buyer as finishing, with both links' do
      ENV['CONNECT_INSTALLMENTS_QR'] = '1'
      installment = gateway_says(state: 'signed', qr_url: qr_link, awaiting_customer: true)
      data = status_data(installment)

      expect(data).to include('status' => 'finishing', 'awaiting_customer' => true, 'qr_url' => qr_link)
      expect(data['continue_url']).to start_with('https://gateway.test/')
    end

    it 'shows a signed contract without the waiting flag with no links' do
      ENV['CONNECT_INSTALLMENTS_QR'] = '1'
      installment = gateway_says(state: 'signed')
      data = status_data(installment)

      expect(data).to include('awaiting_customer' => false, 'qr_url' => nil, 'continue_url' => nil)
    end
  end

  describe 'GET and POST /api/v3/store/connect/installments/availability' do
    it 'is available on a live site and not on a site with the account switched off' do
      get '/api/v3/store/connect/installments/availability', headers: store_headers(key)
      expect(JSON.parse(response.body)).to eq('data' => { 'available' => true })
      expect(response.headers['Cache-Control']).to include('no-store')

      account.update!(enabled: false)
      get '/api/v3/store/connect/installments/availability', headers: store_headers(key)
      expect(JSON.parse(response.body)).to eq('data' => { 'available' => false })
    end

    it 'is not offered to everybody in live mode while the seller is on a test connection' do
      allow(ConnectMarket::Installments::Connection).to receive(:encryption_ready?).and_return(true)
      test_connection = ConnectMarket::Installments::Connection.create!(
        seller: seller, connection_id: 'cn_test', merchant_id: 'merchant-1', mode: 'test',
        api_key: 'key_test', webhook_secret: 'whsec_test'
      )
      account.update!(current_connection: test_connection)

      get '/api/v3/store/connect/installments/availability', headers: store_headers(key)
      expect(JSON.parse(response.body)).to eq('data' => { 'available' => false })
    end

    it 'is available in test mode only with the code, and a test buyer\'s request is flagged on start' do
      ConnectMarket::Installments::Audience.mode = 'test'
      ENV['CONNECT_INSTALLMENTS_TEST_CODE'] = 'k' * 24

      get '/api/v3/store/connect/installments/availability', headers: store_headers(key)
      expect(JSON.parse(response.body)).to eq('data' => { 'available' => false })

      get '/api/v3/store/connect/installments/availability', headers: store_headers(key, 'X-Connect-Installments-Preview' => 'k' * 24)
      expect(JSON.parse(response.body)).to eq('data' => { 'available' => true })

      start_installment(headers: { 'X-Connect-Installments-Preview' => 'k' * 24 })
      expect(response).to have_http_status(:created)
      expect(installment_for(token_from_response).test_buyer).to be(true)
    end
  end

  describe 'the down payment on the site' do
    def signed_with(state: 'awaiting', seller_url: nil, claimed: nil, awaiting_customer: false)
      start_installment(body(program: 'bnpl'))
      installment = installment_for(token_from_response)
      down = ConnectMarket::Installments::Client::DownPayment.new(
        amount_minor: 250_000, state:, expires_at: 3.days.from_now, claimed_at: claimed, seller_url:
      )
      client.set(installment.operation.operation_id, state: 'signed', down_payment: down, awaiting_customer:)
      installment
    end

    def status_data(installment)
      get_status(installment.token)
      JSON.parse(response.body)['data']
    end

    it 'shows the amount, state and deadline of the down payment' do
      data = status_data(signed_with(claimed: 1.hour.ago))

      expect(data['down_payment']).to include('amount' => 250_000, 'state' => 'awaiting')
      expect(data['down_payment']['expires_at']).to be_present
      expect(data['down_payment']['claimed_at']).to be_present
    end

    it 'shows a not received down payment as still waiting' do
      data = status_data(signed_with(state: 'not_received'))

      expect(data['status']).to eq('finishing')
      expect(data['down_payment']).to include('state' => 'not_received')
    end

    it 'keeps the continue link after the session has expired while the down payment waits' do
      installment = signed_with(awaiting_customer: true)
      installment.operation.payment_session.update!(expires_at: 1.minute.ago)
      data = status_data(installment)

      expect(data['continue_url']).to start_with('https://gateway.test/')
    end

    it 'keeps the continue link after the session has expired without the waiting flag' do
      installment = signed_with
      installment.operation.payment_session.update!(expires_at: 1.minute.ago)
      data = status_data(installment)

      expect(data['continue_url']).to start_with('https://gateway.test/')
    end

    it 'shows no continue link after the session has expired once the down payment is received' do
      installment = signed_with(state: 'received')
      installment.operation.payment_session.update!(expires_at: 1.minute.ago)
      data = status_data(installment)

      expect(data['continue_url']).to be_nil
    end

    it 'never shows the seller link to the buyer' do
      installment = signed_with(seller_url: 'https://seller.example.test/d/1')
      data = status_data(installment)

      expect(response.body).not_to include('seller.example.test')
      expect(installment.operation.payment_session.external_data.to_s).not_to include('seller.example.test')
      expect(data['down_payment']).to be_present
    end

    it 'shows no down payment once the contract is completed' do
      installment = signed_with
      client.set(installment.operation.operation_id, state: 'completed')
      data = status_data(installment)

      expect(data['down_payment']).to be_nil
    end
  end
end
