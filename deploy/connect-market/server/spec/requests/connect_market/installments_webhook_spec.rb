require 'rails_helper'

RSpec.describe 'Installments webhook', type: :request do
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
  let(:path) { "/api/v3/webhooks/payments/#{gateway.prefixed_id}" }
  let(:body) do
    { id: 'evt-1', operation_id: session.external_id, occurred_at: Time.current.iso8601 }.to_json
  end

  before do
    @audience_mode = ConnectMarket::Installments::Audience.mode
    ConnectMarket::Installments::Audience.mode = 'live'
    ENV['CONNECT_STOREFRONT_URL'] = 'https://market.example'
    ConnectMarket::Installments::Client.adapter = client
    stub_const('ConnectMarket::Installments::Hold', Class.new { def self.extend(_session, **) = true })
    ConnectMarket::Installments::Account.create!(seller:, merchant_id: "merchant-#{SecureRandom.hex(6)}", status: 'approved', enabled: true)
    ConnectMarket::Installments::CategoryCode.create!(category:, code: 'electronics')
    session
  end

  after do
    ConnectMarket::Installments::Client.adapter = nil
    ConnectMarket::Installments::Audience.mode = @audience_mode
    ENV.delete('CONNECT_STOREFRONT_URL')
  end

  def deliver(signature: 'valid', payload: body)
    post path, params: payload, headers: { 'CONTENT_TYPE' => 'application/json', 'X-Test-Signature' => signature }
  end

  it 'refuses a delivery with a bad signature' do
    expect { deliver(signature: 'forged') }.not_to have_enqueued_job(ConnectMarket::Installments::SyncJob)

    expect(response).to have_http_status(:unauthorized)
  end

  it 'answers 200 and queues a sync for the session of a valid delivery' do
    expect { deliver }.to have_enqueued_job(ConnectMarket::Installments::SyncJob).with(session.id)

    expect(response).to have_http_status(:ok)
  end

  it 'answers 200 without a job for an operation of this store that is not ours' do
    unknown = { id: 'evt-2', operation_id: 'fake-unknown', occurred_at: Time.current.iso8601 }.to_json

    expect { deliver(payload: unknown) }.not_to have_enqueued_job(ConnectMarket::Installments::SyncJob)
    expect(response).to have_http_status(:ok)
  end

  it 'answers 200 to a repeated delivery' do
    deliver
    deliver

    expect(response).to have_http_status(:ok)
  end
end
