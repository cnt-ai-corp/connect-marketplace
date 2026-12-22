require 'rails_helper'

# Fake encryption keys for specs only. The models encrypt the keys once they load.
ActiveRecord::Encryption.configure(primary_key: 'spec-only-not-a-secret', key_derivation_salt: 'spec-only-salt')
require 'spree/api/testing_support/v3/base'

RSpec.describe 'Seller installment connections' do
  let!(:store) { create(:store, default: true) }
  let(:seller) { create(:seller, :approved, store: store, name: 'Shop') }
  let(:seller_user) { create(:admin_user, :without_admin_role).tap { |member| seller.add_user(member) } }
  let(:token) { Spree::Api::V3::TestingSupport.generate_jwt(seller_user, audience: Spree::Api::V3::JwtAuthentication::JWT_AUDIENCE_SELLER) }
  let(:headers) { { 'Authorization' => "Bearer #{token}", 'X-Spree-Seller-Id' => seller.prefixed_id }.merge('Content-Type' => 'application/json') }
  let(:base) { 'https://installments.test' }
  let(:connection_path) { '/api/v3/seller/connect/installments/connection' }
  let(:callback_path) { '/api/v3/seller/connect/installments/callback' }
  let(:env) do
    { 'SPREE_HOST' => 'connect.example.test', 'CONNECT_STOREFRONT_URL' => 'https://store.example.test',
      'CONNECT_INSTALLMENTS_API_URL' => base, 'CONNECT_INSTALLMENTS_PLATFORM_ID' => 'platform-test',
      'CONNECT_INSTALLMENTS_PLATFORM_SECRET' => 'platform-secret-test' }
  end
  # The state the server generated, read from the request it sent to the gateway.
  let(:sent) { {} }

  around do |example|
    previous = env.keys.to_h { |key| [key, ENV.fetch(key, nil)] }
    env.each { |key, value| ENV[key] = value }
    example.run
  ensure
    previous.each { |key, value| value.nil? ? ENV.delete(key) : ENV[key] = value }
  end

  before do
    https!
    allow(ConnectMarket::Installments::Connection).to receive(:encryption_ready?).and_return(true)
    stub_const('ConnectMarket::Installments::Gateway', Class.new(Spree::PaymentMethod))
    ConnectMarket::Installments::Gateway.create!(store: store, name: 'Рассрочка', active: true,
                                                 storefront_visible: true, capture_method: 'manual')
    stub_request(:post, "#{base}/v1/connect/requests").to_return do |request|
      sent[:state] = JSON.parse(request.body)['state']
      { status: 200, headers: { 'Content-Type' => 'application/json' }, body: {
        requestId: 'rq_1', authorizeUrl: 'https://connect.example.test/authorize/rq_1', expiresAt: '2027-01-01T10:15:00Z'
      }.to_json }
    end
  end

  def start_connection
    post connection_path, headers: headers
  end

  def stub_token(status: 200)
    stub_request(:post, "#{base}/v1/connect/token").to_return(
      status: status, headers: { 'Content-Type' => 'application/json' },
      body: { connectionId: 'cn_1', merchantId: 'mer_1', mode: 'test', apiKey: 'key_1', webhookSecret: 'whsec_1' }.to_json
    )
  end

  def return_from_gateway(state: sent[:state], code: 'code_1', request_id: 'rq_1', **extra)
    get callback_path, params: { state: state, code: code, requestId: request_id }.merge(extra)
  end

  def panel_result
    response.location.to_s[/installments=(\w+)/, 1]
  end

  describe 'POST /api/v3/seller/connect/installments/connection' do
    it 'returns the authorize address and sets the state cookie for the callback path only' do
      start_connection

      expect(response).to have_http_status(:ok)
      expect(JSON.parse(response.body)['data']['authorize_url']).to eq('https://connect.example.test/authorize/rq_1')
      cookie = response.headers['Set-Cookie'].to_s
      expect(cookie).to include('connect_installments=')
      expect(cookie).to include('path=/api/v3/seller/connect/installments')
      expect(cookie).to match(/secure/i)
      expect(cookie).to match(/httponly/i)
      expect(cookie).to match(/samesite=lax/i)
    end

    it 'answers 503 when installments are not configured' do
      ENV.delete('CONNECT_INSTALLMENTS_API_URL')

      start_connection

      expect(response).to have_http_status(:service_unavailable)
      expect(JSON.parse(response.body)['error']['code']).to eq('installments_unavailable')
      expect(a_request(:post, "#{base}/v1/connect/requests")).not_to have_been_made
    end

    it 'answers 503 without an encryption key, and stores nothing' do
      allow(ConnectMarket::Installments::Connection).to receive(:encryption_ready?).and_return(false)

      start_connection

      expect(response).to have_http_status(:service_unavailable)
      expect(ConnectMarket::Installments::ConnectionRequest.count).to eq(0)
    end

    it 'refuses a seller API key, which may not connect a shop' do
      key = ConnectMarket::SellerApiKey.create!(seller: seller, user: seller_user, name: 'CI', scopes: ['read_products'])

      post connection_path, headers: { 'Authorization' => "Bearer #{key.plaintext_token}", 'X-Spree-Seller-Id' => seller.prefixed_id }

      expect(response).to have_http_status(:forbidden)
      expect(a_request(:post, "#{base}/v1/connect/requests")).not_to have_been_made
    end
  end

  describe 'GET /api/v3/seller/connect/installments/callback' do
    it 'connects the shop and returns to the panel, then clears the cookie' do
      stub_token
      start_connection

      return_from_gateway

      expect(panel_result).to eq('connected')
      expect(response.headers['Set-Cookie'].to_s).to include('connect_installments=;')
      expect(ConnectMarket::Installments::Account.find_by(seller: seller)).to have_attributes(merchant_id: 'mer_1', enabled: false)
    end

    it 'refuses a state that does not match the cookie of this browser' do
      stub_token
      start_connection

      return_from_gateway(state: 'someone-elses-state')

      expect(panel_result).to eq('failed')
      expect(a_request(:post, "#{base}/v1/connect/token")).not_to have_been_made
    end

    it 'refuses a return with no cookie in this browser' do
      stub_token

      return_from_gateway(state: 'someone-elses-state')

      expect(panel_result).to eq('failed')
      expect(a_request(:post, "#{base}/v1/connect/token")).not_to have_been_made
    end

    it 'refuses an expired request' do
      stub_token
      start_connection
      ConnectMarket::Installments::ConnectionRequest.last.update!(expires_at: 1.minute.ago)

      return_from_gateway

      expect(panel_result).to eq('failed')
      expect(ConnectMarket::Installments::Account.find_by(seller: seller)).to be_nil
    end

    it 'refuses a seller who has lost the right to change the profile before the return' do
      stub_token
      start_connection
      seller.remove_user(seller_user)

      return_from_gateway

      expect(panel_result).to eq('failed')
      expect(a_request(:post, "#{base}/v1/connect/token")).not_to have_been_made
    end

    it 'reports denied when the person refused, without exchanging anything' do
      stub_token
      start_connection

      return_from_gateway(error: 'access_denied', code: nil)

      expect(panel_result).to eq('denied')
      expect(a_request(:post, "#{base}/v1/connect/token")).not_to have_been_made
    end

    it 'does not complete the same return twice' do
      stub_token
      start_connection
      return_from_gateway
      expect(panel_result).to eq('connected')

      return_from_gateway

      expect(panel_result).to eq('failed')
      expect(a_request(:post, "#{base}/v1/connect/token")).to have_been_made.once
    end
  end

  describe 'DELETE /api/v3/seller/connect/installments/connection' do
    def connect_shop
      stub_token
      start_connection
      return_from_gateway
    end

    it 'turns installments off and reports none' do
      connect_shop
      revoke = stub_request(:post, "#{base}/v1/connect/connections/cn_1/revoke").to_return(status: 200, body: '{}')

      delete connection_path, headers: headers

      expect(response).to have_http_status(:ok)
      expect(JSON.parse(response.body)['data']).to eq('status' => 'none')
      expect(revoke).to have_been_requested
      expect(ConnectMarket::Installments::Account.find_by(seller: seller)).to have_attributes(status: 'none', enabled: false)
    end

    it 'answers 422 while a purchase is still open, and keeps the connection' do
      connect_shop
      ConnectMarket::Installments::Operation.create!(seller: seller, operation_id: 'or_1', fingerprint: 'fp', state: 'open')

      delete connection_path, headers: headers

      expect(response).to have_http_status(:unprocessable_content)
      expect(JSON.parse(response.body)['error']['message']).to eq(I18n.t('connect_market.errors.installments.unfinished_purchases'))
      expect(ConnectMarket::Installments::Account.find_by(seller: seller)).to have_attributes(enabled: false, status: 'approved')
    end
  end
end
