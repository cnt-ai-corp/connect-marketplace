require 'rails_helper'
require 'spree/api/testing_support/v3/base'

RSpec.describe 'Installment of a marketplace order' do
  let!(:store) { create(:store, default: true).tap { |shop| create(:market, store: shop, currency: 'RUB') } }
  let(:seller) { create(:seller, :approved, store:) }
  let(:category) { create(:category, name: 'Phones') }
  let(:product) { create(:product, store:, seller:, categories: [category]).tap { |item| item.default_variant.set_price('RUB', BigDecimal('500')) } }
  let(:owner) { create(:customer) }
  let(:stranger) { create(:customer) }
  let(:api_key) { create(:api_key, :publishable, store:) }
  let(:client) { FakeInstallmentsClient.new }
  let(:order) do
    create(:order_with_line_items, store:, currency: 'RUB', line_items_price: BigDecimal('500'),
                                   variants: [product.default_variant], customer: owner)
  end
  let(:gateway) do
    ConnectMarket::Installments::Gateway.create!(store:, name: 'Рассрочка', active: false,
                                                 storefront_visible: true, capture_method: 'manual')
  end
  let!(:account) do
    ConnectMarket::Installments::Account.create!(seller:, merchant_id: 'merchant-1', status: 'approved', enabled: true)
  end
  let(:summary) do
    { partner_title: 'Партнёр', program: 'bnpl', plan_title: '3 месяца', down_payment: 0, markup: 0,
      regular_payment: 1000, last_due_date: '2027-03-22', total_amount: 3000, schedule: [] }
  end

  before do
    @audience_mode = ConnectMarket::Installments::Audience.mode
    ConnectMarket::Installments::Audience.mode = 'live'
    ENV['CONNECT_STOREFRONT_URL'] = 'https://market.example'
    ConnectMarket::Installments::Client.adapter = client
    ConnectMarket::Installments::CategoryCode.create!(category:, code: 'electronics')
    stub_const('ConnectMarket::Installments::Hold', Class.new { def self.extend(_session, **) = true })
  end

  after do
    ConnectMarket::Installments::Client.adapter = nil
    ConnectMarket::Installments::Audience.mode = @audience_mode
    ENV.delete('CONNECT_STOREFRONT_URL')
  end

  # A contract opened on the order, then the order placed. The state is what
  # the gateway answered, kept on the contract as Sync would keep it.
  def placed_with_contract(state: 'completed')
    session = gateway.create_payment_session(order: order)
    session.installment_operation.update!(state: state)
    client.set(session.external_id, state: state)
    client.set_summary(session.external_id, summary)
    order.update_columns(completed_at: Time.current)
    session
  end

  def placed_without_contract
    order.update_columns(completed_at: Time.current)
  end

  def jwt_for(customer)
    "Bearer #{Spree::Api::V3::TestingSupport.generate_jwt(customer)}"
  end

  def get_installment(headers = {})
    get "/api/v3/store/connect/orders/#{order.prefixed_id}/installment",
        headers: { 'x-spree-api-key' => api_key.token }.merge(headers)
  end

  it 'shows the program and the summary to the buyer who placed the order, with no store' do
    placed_with_contract

    get_installment('Authorization' => jwt_for(owner))

    expect(response).to have_http_status(:ok)
    expect(response.headers['Cache-Control']).to include('no-store')
    data = JSON.parse(response.body)['data']
    expect(data).to include('program' => 'bnpl')
    expect(data['summary']).to include('partner_title' => 'Партнёр', 'total_amount' => 3000)
  end

  it 'shows it to a guest who holds the order token' do
    placed_with_contract

    get_installment('x-spree-token' => order.token)

    expect(response).to have_http_status(:ok)
    expect(JSON.parse(response.body)['data']['summary']).to include('partner_title' => 'Партнёр')
  end

  it 'answers another buyer\'s order with 404' do
    placed_with_contract

    get_installment('Authorization' => jwt_for(stranger))

    expect(response).to have_http_status(:not_found)
  end

  it 'answers an order without the buyer\'s token with 404' do
    placed_with_contract

    get_installment

    expect(response).to have_http_status(:not_found)
  end

  it 'answers an ordinary order with no data, and asks the gateway nothing' do
    placed_without_contract
    expect(client).not_to receive(:summary)

    get_installment('Authorization' => jwt_for(owner))

    expect(response).to have_http_status(:ok)
    expect(JSON.parse(response.body)).to eq('data' => nil)
    expect(client.calls).to be_empty
    expect(client.program_calls).to be_empty
  end

  it 'answers the program with no summary when the gateway cannot be reached' do
    placed_with_contract
    client.unavailable!

    get_installment('Authorization' => jwt_for(owner))

    expect(response).to have_http_status(:ok)
    data = JSON.parse(response.body)['data']
    expect(data).to include('program' => 'bnpl', 'summary' => nil)
  end

  it 'shows no summary while the contract is signed but not completed' do
    placed_with_contract(state: 'signed')

    get_installment('Authorization' => jwt_for(owner))

    expect(response).to have_http_status(:ok)
    expect(JSON.parse(response.body)['data']).to include('program' => 'bnpl', 'summary' => nil)
  end
end
