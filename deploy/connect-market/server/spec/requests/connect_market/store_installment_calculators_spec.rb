require 'rails_helper'
require 'spree/api/testing_support/v3/base'

RSpec.describe 'Installment calculator' do
  let!(:store) { create(:store, default: true, default_currency: 'RUB', supported_currencies: 'RUB') }
  let(:seller) { create(:seller, :approved, store: store, name: 'MOVLAEV') }
  let(:site) { ConnectMarket::SellerSites::Provision.call(seller: seller, domain: 'movlaev.example.test', code: 'movlaev') }
  let(:site_key) { create(:api_key, :publishable, store: store, channel: site.channel) }
  let(:market_key) { create(:api_key, :publishable, store: store) }
  let!(:stock_location) { create(:stock_location, seller: seller, default: true, backorderable_default: false) }
  let(:category) { create(:category, name: 'Phones') }
  let(:product) { create(:product, store: store, seller: seller, categories: [category]).tap { |item| item.default_variant.set_price('RUB', BigDecimal('500')) } }
  let(:variant) { product.default_variant }
  let(:client) { FakeInstallmentsClient.new }
  let!(:gateway) do
    ConnectMarket::Installments::Gateway.create!(store: store, name: 'Рассрочка', active: true,
                                                 storefront_visible: true, capture_method: 'manual')
  end
  let!(:account) do
    ConnectMarket::Installments::Account.create!(seller: seller, merchant_id: 'merchant-1', status: 'approved', enabled: true)
  end
  let!(:coding) { ConnectMarket::Installments::CategoryCode.create!(category: category, code: 'electronics') }
  let(:preview_code) { 'x' * 24 }

  before do
    @audience_mode = ConnectMarket::Installments::Audience.mode
    ConnectMarket::Installments::Audience.mode = 'live'
    ConnectMarket::Installments::Client.adapter = client
    ENV['CONNECT_INSTALLMENTS_TEST_CODE'] = preview_code
    site.channel.add_products([product.id])
  end

  after do
    ConnectMarket::Installments::Client.adapter = nil
    ConnectMarket::Installments::Audience.mode = @audience_mode
    ENV.delete('CONNECT_INSTALLMENTS_TEST_CODE')
  end

  let(:option) do
    { program: 'bnpl', title: 'Рассрочка', down_payment: 0, installments: 3, interval: 'month',
      regular_payment: 16_666_667, markup: 0, total_amount: 5_000_000 }
  end

  def calculate(api_key:, items: [{ quantity: 1 }], headers: {})
    rows = items.map { |row| { variant_id: variant.prefixed_id }.merge(row) }
    post '/api/v3/store/connect/installments/calculator', params: { items: rows }.to_json,
                                                          headers: { 'x-spree-api-key' => api_key.token, 'Content-Type' => 'application/json' }.merge(headers)
  end

  def data
    JSON.parse(response.body)['data']
  end

  def empty_answer?
    data == { 'valid_until' => nil, 'options' => [] }
  end

  describe 'a seller site' do
    before { client.calculator_result = { valid_until: 5.minutes.from_now, options: [option] } }

    it 'answers the options of the seller for the price of the catalogue, not of the browser' do
      calculate(api_key: site_key, items: [{ quantity: 2, price: 1 }])

      expect(response).to have_http_status(:ok)
      expect(response.headers['Cache-Control']).to eq('no-store')
      expect(data['options']).to eq([option.stringify_keys])
      expect(data['valid_until']).to be_present
      expect(client.calculator_calls.last).to include(merchant_id: 'merchant-1', price: 100_000, category: 'electronics')
    end

    it 'answers empty in test mode without the preview code, and the options with it' do
      ConnectMarket::Installments::Audience.mode = 'test'

      calculate(api_key: site_key)
      expect(empty_answer?).to be(true)
      expect(client.calculator_calls).to be_empty

      calculate(api_key: site_key, headers: { 'X-Connect-Installments-Preview' => preview_code })
      expect(data['options']).to eq([option.stringify_keys])
    end

    it 'answers empty when the payment method is not active, unless the preview code is right' do
      gateway.update!(active: false)

      calculate(api_key: site_key)
      expect(empty_answer?).to be(true)

      ConnectMarket::Installments::Audience.mode = 'test'
      calculate(api_key: site_key, headers: { 'X-Connect-Installments-Preview' => preview_code })
      expect(data['options']).to eq([option.stringify_keys])
      expect(client.calculator_calls.size).to eq(1)
    end
  end

  describe 'the marketplace' do
    before do
      product
      client.calculator_result = { valid_until: 5.minutes.from_now, options: [option] }
    end

    it 'answers the options of the single seller of the products' do
      calculate(api_key: market_key)

      expect(data['options']).to eq([option.stringify_keys])
      expect(client.calculator_calls.last).to include(merchant_id: 'merchant-1', price: 50_000)
    end

    it 'answers empty for products of two sellers' do
      other_seller = create(:seller, :approved, store: store, name: 'Other')
      other_product = create(:product, store: store, seller: other_seller, categories: [category])
                        .tap { |item| item.default_variant.set_price('RUB', BigDecimal('300')) }
      ConnectMarket::Installments::Account.create!(seller: other_seller, merchant_id: 'merchant-2', status: 'approved', enabled: true)

      post '/api/v3/store/connect/installments/calculator',
           params: { items: [{ variant_id: variant.prefixed_id, quantity: 1 }, { variant_id: other_product.default_variant.prefixed_id, quantity: 1 }] }.to_json,
           headers: { 'x-spree-api-key' => market_key.token, 'Content-Type' => 'application/json' }

      expect(empty_answer?).to be(true)
      expect(client.calculator_calls).to be_empty
    end

    it 'answers empty while the seller connection is a test connection in live mode' do
      allow(ConnectMarket::Installments::Connection).to receive(:encryption_ready?).and_return(true)
      connection = ConnectMarket::Installments::Connection.create!(
        seller: seller, connection_id: 'cn_test', merchant_id: 'merchant-1', mode: 'test', api_key: 'key_test', webhook_secret: 'whsec_test'
      )
      account.update!(current_connection: connection)

      calculate(api_key: market_key)

      expect(empty_answer?).to be(true)
      expect(client.calculator_calls).to be_empty
    end

    it 'answers empty, without a gateway call, when the audience is closed' do
      ConnectMarket::Installments::Audience.mode = 'test'

      calculate(api_key: market_key)

      expect(empty_answer?).to be(true)
      expect(client.calculator_calls).to be_empty
    end

    it 'answers empty, without a gateway call, when no payment method is active' do
      gateway.update!(active: false)

      calculate(api_key: market_key)

      expect(empty_answer?).to be(true)
      expect(client.calculator_calls).to be_empty
    end

    it 'answers empty, without a gateway call, for a product that is not published' do
      draft = create(:product, store: store, seller: seller, status: 'draft', categories: [category])
                 .tap { |item| item.default_variant.set_price('RUB', BigDecimal('300')) }

      post '/api/v3/store/connect/installments/calculator',
           params: { items: [{ variant_id: draft.default_variant.prefixed_id, quantity: 1 }] }.to_json,
           headers: { 'x-spree-api-key' => market_key.token, 'Content-Type' => 'application/json' }

      expect(empty_answer?).to be(true)
      expect(client.calculator_calls).to be_empty
    end

    it 'answers empty for a variant of another store' do
      other_store = create(:store, default_currency: 'RUB', supported_currencies: 'RUB')
      foreign_seller = create(:seller, :approved, store: other_store, name: 'Foreign')
      foreign = create(:product, store: other_store, seller: foreign_seller, categories: [category])
                  .tap { |item| item.default_variant.set_price('RUB', BigDecimal('300')) }

      post '/api/v3/store/connect/installments/calculator',
           params: { items: [{ variant_id: foreign.default_variant.prefixed_id, quantity: 1 }] }.to_json,
           headers: { 'x-spree-api-key' => market_key.token, 'Content-Type' => 'application/json' }

      expect(empty_answer?).to be(true)
      expect(client.calculator_calls).to be_empty
    end
  end

  it 'answers 503 when the gateway cannot be reached' do
    client.unavailable!
    site.channel.add_products([product.id])

    calculate(api_key: site_key)

    expect(response).to have_http_status(:service_unavailable)
  end

  it 'answers 422 for lines that are not valid, before the mode is checked' do
    ConnectMarket::Installments::Audience.mode = 'off'
    [[], Array.new(51) { { variant_id: 'x', quantity: 1 } }, 'x', [{ quantity: 1 }], [{ variant_id: 5, quantity: 1 }]].each do |rows|
      [site_key, market_key].each do |api_key|
        post '/api/v3/store/connect/installments/calculator', params: { items: rows }.to_json,
                                                              headers: { 'x-spree-api-key' => api_key.token, 'Content-Type' => 'application/json' }
        expect(response).to have_http_status(:unprocessable_content)
      end
    end

    calculate(api_key: site_key, items: [{ quantity: 100 }])
    expect(response).to have_http_status(:unprocessable_content)

    calculate(api_key: market_key, items: [{ quantity: 0 }])
    expect(response).to have_http_status(:unprocessable_content)
    expect(client.calculator_calls).to be_empty
  end
end
