require 'rails_helper'

RSpec.describe 'Installment kinds for a cart' do
  let!(:store) { create(:store, default: true).tap { |shop| create(:market, store: shop, currency: 'RUB') } }
  let(:seller) { create(:seller, :approved, store:) }
  let(:category) { create(:category, name: 'Phones') }
  let(:product) { create(:product, store:, seller:, categories: [category]).tap { |item| item.default_variant.set_price('RUB', BigDecimal('500')) } }
  let(:api_key) { create(:api_key, :publishable, store:) }
  let(:client) { FakeInstallmentsClient.new }
  let(:cart) do
    create(:cart_with_line_items, customer: nil, store:, currency: 'RUB', line_items_count: 0).tap do |guest_cart|
      create(:line_item, order: guest_cart, variant: product.default_variant, quantity: 1)
      guest_cart.reload.recalculate_totals!
    end
  end

  before do
    @audience_mode = ConnectMarket::Installments::Audience.mode
    ConnectMarket::Installments::Audience.mode = 'live'
    ConnectMarket::Installments::Client.adapter = client
    ConnectMarket::Installments::CategoryCode.create!(category:, code: 'electronics')
    ConnectMarket::Installments::Account.create!(seller:, merchant_id: 'merchant-1', status: 'approved', enabled: true)
    allow(Rails).to receive(:cache).and_return(ActiveSupport::Cache::MemoryStore.new)
  end

  after do
    ConnectMarket::Installments::Client.adapter = nil
    ConnectMarket::Installments::Audience.mode = @audience_mode
  end

  def programs_for(cart_id, headers = {})
    get "/api/v3/store/connect/carts/#{cart_id}/installment_programs",
        headers: { 'x-spree-api-key' => api_key.token }.merge(headers)
  end

  it 'lists the kinds for the buyer\'s own cart, and tells nobody to keep it' do
    programs_for(cart.prefixed_id, 'x-spree-token' => cart.token)

    expect(response).to have_http_status(:ok)
    expect(response.headers['Cache-Control']).to include('no-store')
    expect(JSON.parse(response.body)['data'].map { |row| row['program'] }).to eq(%w[bnpl])
  end

  it 'answers a cart without the buyer\'s token the same as a cart that does not exist' do
    programs_for(cart.prefixed_id)
    without_token = response.status

    programs_for(cart.prefixed_id, 'x-spree-token' => 'not-the-token')
    expect(response.status).to eq(404)
    expect(without_token).to eq(404)
  end

  it 'answers a completed cart with 404' do
    cart.update_columns(completed_at: Time.current)
    programs_for(cart.prefixed_id, 'x-spree-token' => cart.token)

    expect(response).to have_http_status(:not_found)
  end

  it 'answers an empty list when no gateway is described' do
    ConnectMarket::Installments::Client.adapter = nil
    programs_for(cart.prefixed_id, 'x-spree-token' => cart.token)

    expect(JSON.parse(response.body)['data']).to eq([])
  end

  it 'answers 503 with a retry code when the gateway is down, and lists again once it is back' do
    client.unavailable!
    programs_for(cart.prefixed_id, 'x-spree-token' => cart.token)

    expect(response).to have_http_status(:service_unavailable)
    expect(JSON.parse(response.body)['error']['code']).to eq('gateway_error')

    ConnectMarket::Installments::Client.adapter = FakeInstallmentsClient.new
    programs_for(cart.prefixed_id, 'x-spree-token' => cart.token)

    expect(response).to have_http_status(:ok)
    expect(JSON.parse(response.body)['data'].map { |row| row['program'] }).to eq(%w[bnpl])
  end

  it 'answers an empty list when the gateway refuses for good' do
    allow(client).to receive(:programs).and_raise(ConnectMarket::Installments::Client::Refused, 'refused')
    programs_for(cart.prefixed_id, 'x-spree-token' => cart.token)

    expect(response).to have_http_status(:ok)
    expect(JSON.parse(response.body)['data']).to eq([])
  end
end
