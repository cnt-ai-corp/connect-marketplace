require 'rails_helper'
require 'spree/api/testing_support/v3/base'

RSpec.describe 'Seller down payments' do
  let!(:store) { create(:store, default: true).tap { |shop| create(:market, store: shop, currency: 'RUB') } }
  let(:seller) { create(:seller, :approved, store: store, name: 'MOVLAEV') }
  let(:other_seller) { create(:seller, :approved, store: store, name: 'Other shop') }
  let(:seller_user) { create(:admin_user, :without_admin_role).tap { |user| seller.add_user(user) } }
  let(:token) { Spree::Api::V3::TestingSupport.generate_jwt(seller_user, audience: Spree::Api::V3::JwtAuthentication::JWT_AUDIENCE_SELLER) }
  let(:headers) do
    { 'Authorization' => "Bearer #{token}", 'X-Spree-Seller-Id' => seller.prefixed_id, 'Content-Type' => 'application/json' }
  end
  let(:category) { create(:category, name: 'Phones') }
  let(:client) { FakeInstallmentsClient.new }
  let(:hold_calls) { [] }
  let(:gateway) do
    ConnectMarket::Installments::Gateway.create!(store: store, name: 'Рассрочка', active: false,
                                                 storefront_visible: true, capture_method: 'manual')
  end

  around do |example|
    previous = ConnectMarket::Installments::Client.adapter
    ConnectMarket::Installments::Client.adapter = client
    example.run
  ensure
    ConnectMarket::Installments::Client.adapter = previous
  end

  before do
    @audience_mode = ConnectMarket::Installments::Audience.mode
    ConnectMarket::Installments::Audience.mode = 'live'
    ENV['CONNECT_STOREFRONT_URL'] = 'https://market.example'
    allow(ConnectMarket::Installments::Hold).to receive(:extend) { |*| true }
    ConnectMarket::Installments::CategoryCode.create!(category:, code: 'electronics')
  end

  after do
    ConnectMarket::Installments::Audience.mode = @audience_mode
    ENV.delete('CONNECT_STOREFRONT_URL')
  end

  def approve(shop)
    ConnectMarket::Installments::Account.create!(seller: shop, status: 'approved', merchant_id: "merchant-#{shop.id}", enabled: true)
  end

  # A contract of the given seller that is signed and waits for its down payment.
  def waiting_contract(shop, name:, expires_in: 3.days, seller_url: nil)
    approve(shop) unless ConnectMarket::Installments::Account.exists?(seller: shop)
    product = create(:product, store: store, seller: shop, categories: [category], name: name)
    product.default_variant.set_price('RUB', BigDecimal('500'))
    order = create(:order_with_line_items, store: store, currency: 'RUB', line_items_price: BigDecimal('500'),
                                           variants: [product.default_variant])
    session = gateway.create_payment_session(order: order)
    client.set(session.external_id, state: 'signed', down_payment: ConnectMarket::Installments::Client::DownPayment.new(
      amount_minor: 250_000, state: 'awaiting', expires_at: expires_in.from_now, claimed_at: nil, seller_url: seller_url
    ))
    ConnectMarket::Installments::Sync.call(session)
    session
  end

  def list(request_headers = headers)
    get '/api/v3/seller/connect/installments/down_payments', headers: request_headers
    JSON.parse(response.body)['data']
  end

  it 'lists only this seller\'s waiting down payments, soonest deadline first' do
    later = waiting_contract(seller, name: 'Later', expires_in: 5.days)
    sooner = waiting_contract(seller, name: 'Sooner', expires_in: 1.day)
    waiting_contract(other_seller, name: 'Foreign', expires_in: 1.day)

    rows = list

    expect(rows.map { |row| row['id'] }).to eq([sooner.prefixed_id, later.prefixed_id])
    expect(rows.first).to include('amount' => 250_000, 'currency' => 'RUB', 'state' => 'awaiting', 'url' => nil)
    expect(rows.first['total']).to be_present
    expect(rows.first['items']).to eq([{ 'name' => 'Sooner', 'quantity' => 1 }])
  end

  it 'answers with the seller link when the gateway sent one' do
    waiting_contract(seller, name: 'Linked', seller_url: 'https://seller.example.test/d/1')

    expect(list.first['url']).to eq('https://seller.example.test/d/1')
  end

  it 'shows no buyer name, phone or address' do
    waiting_contract(seller, name: 'Private')
    get '/api/v3/seller/connect/installments/down_payments', headers: headers

    row = JSON.parse(response.body)['data'].first
    expect(row.keys).not_to include('name', 'phone', 'address', 'comment', 'contact', 'customer')
    expect(response.body).not_to include(seller_user.email)
  end

  it 'answers an empty list when nothing waits' do
    expect(list).to eq([])
  end

  it 'refuses a request without a sign-in' do
    get '/api/v3/seller/connect/installments/down_payments', headers: { 'X-Spree-Seller-Id' => seller.prefixed_id }

    expect(response).to have_http_status(:unauthorized)
  end
end
