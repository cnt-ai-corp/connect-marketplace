require 'rails_helper'
require 'spree/api/testing_support/v3/base'

RSpec.describe 'Buyer OAuth consent', type: :request do
  include ActiveSupport::Testing::TimeHelpers

  let!(:store) { create(:store, default: true) }
  let(:api_key) { create(:api_key, :publishable, store: store) }
  let(:publishable_headers) { { 'x-spree-api-key' => api_key.token } }
  let(:customer) { create(:customer) }
  let(:customer_headers) do
    publishable_headers.merge(
      'Authorization' => "Bearer #{Spree::Api::V3::TestingSupport.generate_jwt(customer)}"
    )
  end

  let(:storefront_url) { 'https://store.test' }
  let(:redirect_uri) { 'http://localhost:3118/callback' }
  let(:buyer_app) do
    store.oauth_applications.create!(name: 'Buyer Assistant', redirect_uri: redirect_uri, confidential: false)
  end
  let(:resource) { 'https://market.test/api/v3/store' }
  let(:verifier) { SecureRandom.urlsafe_base64(48) }
  let(:challenge) { Base64.urlsafe_encode64(Digest::SHA256.digest(verifier), padding: false) }
  let(:state) { 'state-xyz' }

  # Requests arrive on the public host; the examples that cover the storefront's
  # internal address switch to `web:3000` themselves.
  before { host! 'market.test' }

  around do |example|
    previous = ENV.to_h.slice('CONNECT_BUYER_OAUTH_CLIENT_IDS', 'CONNECT_STOREFRONT_URL', 'SPREE_HOST')
    ENV['CONNECT_BUYER_OAUTH_CLIENT_IDS'] = buyer_app.uid
    ENV['CONNECT_STOREFRONT_URL'] = storefront_url
    ENV['SPREE_HOST'] = 'market.test'
    example.run
  ensure
    %w[CONNECT_BUYER_OAUTH_CLIENT_IDS CONNECT_STOREFRONT_URL SPREE_HOST].each { |key| ENV.delete(key) }
    ENV.update(previous)
  end

  def authorize_params(overrides = {})
    {
      client_id: buyer_app.uid, redirect_uri: redirect_uri, response_type: 'code',
      state: state, code_challenge: challenge, code_challenge_method: 'S256',
      scope: 'shop', resource: resource
    }.merge(overrides)
  end

  def code_from(redirect)
    Rack::Utils.parse_query(URI.parse(redirect).query)['code']
  end

  def exchange(code, overrides = {})
    post '/oauth/token', params: {
      grant_type: 'authorization_code', code: code, redirect_uri: redirect_uri,
      client_id: buyer_app.uid, code_verifier: verifier, resource: resource
    }.merge(overrides)
  end

  def grant_for_buyer!
    post '/api/v3/store/connect/oauth/authorization', params: authorize_params, headers: customer_headers
    code_from(response.parsed_body['redirect_uri'])
  end

  describe 'protected resource metadata' do
    it 'advertises only the shop scope for the store resource' do
      get '/api/v3/oauth/protected-resource/store'

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body['scopes_supported']).to eq(['shop'])
    end

    it 'keeps the admin resource free of the shop scope' do
      get '/api/v3/oauth/protected-resource/admin'

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body['scopes_supported']).not_to include('shop')
    end
  end

  describe '/oauth/authorize' do
    it 'sends a store-resource request to the storefront consent page' do
      get '/oauth/authorize', params: authorize_params

      expect(response).to have_http_status(:found)
      expect(response.location).to start_with("#{storefront_url}/ru/ru/account/agents/authorize?")
      expect(response.location).to include("client_id=#{buyer_app.uid}")
    end

    it 'never remembers the admin return cookie or sends a buyer to the dashboard' do
      get '/oauth/authorize', params: authorize_params

      expect(response.cookies['cm_admin_return_to']).to be_nil
      expect(response.location).not_to include('/dashboard')
    end

    it 'sends a request without the store resource to the dashboard as before' do
      get '/oauth/authorize', params: authorize_params.except(:resource)

      expect(response).to have_http_status(:found)
      expect(response.location).to include("/#{store.prefixed_id}/oauth/authorize?")
      expect(response.location).not_to include('/account/agents/')
    end
  end

  describe 'consent API' do
    context 'when the request is valid' do
      it 'shows the client name, the shop scope and the redirect host' do
        get '/api/v3/store/connect/oauth/authorization', params: authorize_params, headers: customer_headers

        expect(response).to have_http_status(:ok)
        expect(response.parsed_body).to include(
          'client_name' => 'Buyer Assistant', 'scopes' => ['shop'],
          'redirect_host' => 'localhost', 'resource' => resource
        )
      end

      it 'approves with a code that carries the state back unchanged' do
        post '/api/v3/store/connect/oauth/authorization', params: authorize_params, headers: customer_headers

        expect(response).to have_http_status(:ok)
        expect(response.parsed_body['redirect_uri']).to include('code=')
        expect(Rack::Utils.parse_query(URI.parse(response.parsed_body['redirect_uri']).query)['state']).to eq(state)
      end

      it 'exchanges the code for a customer-owned shop token bound to the store resource' do
        code = grant_for_buyer!

        exchange(code)

        expect(response).to have_http_status(:ok)
        expect(response.parsed_body['access_token']).to be_present
        token = Spree::OauthAccessToken.last
        expect(token.resource_owner).to eq(customer)
        expect(token.scopes.to_s).to eq('shop')
        expect(token.resource).to include('/api/v3/store')
      end

      it 'names the public store resource when the storefront calls over the internal host' do
        host! 'web:3000'

        get '/api/v3/store/connect/oauth/authorization', params: authorize_params, headers: customer_headers

        expect(response.parsed_body['resource']).to eq('https://market.test/api/v3/store')
      end

      it 'stores the public store resource on the grant' do
        host! 'web:3000'

        post '/api/v3/store/connect/oauth/authorization', params: authorize_params, headers: customer_headers

        expect(Spree::OauthAccessGrant.last.resource).to eq('https://market.test/api/v3/store')
      end

      it 'accepts the token from a grant consented over the internal host on the public buyer MCP endpoint' do
        host! 'web:3000'
        code = grant_for_buyer!

        host! 'market.test'
        exchange(code)
        expect(response).to have_http_status(:ok)
        access_token = response.parsed_body['access_token']

        post '/api/v3/store/mcp',
             params: { jsonrpc: '2.0', id: 1, method: 'tools/list' }.to_json,
             headers: { 'Authorization' => "Bearer #{access_token}", 'Content-Type' => 'application/json' }

        expect(response).to have_http_status(:ok)
        expect(response.parsed_body['error']).to be_nil
      end

      it 'refuses an exchange whose resource names another host' do
        host! 'web:3000'
        code = grant_for_buyer!

        host! 'market.test'
        exchange(code, resource: 'https://other.test/api/v3/store')

        expect(response.parsed_body['error']).to eq('invalid_target')
        expect(Spree::OauthAccessToken.count).to eq(0)
      end

      it 'uses the request host when SPREE_HOST is not set' do
        host! 'web:3000'
        ENV.delete('SPREE_HOST')

        get '/api/v3/store/connect/oauth/authorization', params: authorize_params, headers: customer_headers

        expect(response.parsed_body['resource']).to eq('http://web:3000/api/v3/store')
      end

      it 'grants only shop even when the client asked for a staff permission' do
        post '/api/v3/store/connect/oauth/authorization',
             params: authorize_params(scope: 'read_products write_products'), headers: customer_headers

        expect(response).to have_http_status(:ok)
        expect(Spree::OauthAccessGrant.last.scopes.to_s).to eq('shop')
      end
    end

    it 'denies with an access_denied redirect' do
      delete '/api/v3/store/connect/oauth/authorization', params: authorize_params, headers: customer_headers

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body['redirect_uri']).to include('error=access_denied')
    end

    it 'refuses a request without a customer session, even with a publishable key' do
      post '/api/v3/store/connect/oauth/authorization', params: authorize_params, headers: publishable_headers

      expect(response).to have_http_status(:unauthorized)
    end

    it 'refuses a staff token' do
      admin = create(:admin_user)
      staff_headers = publishable_headers.merge(
        'Authorization' => "Bearer #{Spree::Api::V3::TestingSupport.generate_jwt(admin)}"
      )

      post '/api/v3/store/connect/oauth/authorization', params: authorize_params, headers: staff_headers

      expect(response).to have_http_status(:unauthorized)
    end

    it 'answers 404 for a client that is not on the allow-list' do
      ENV['CONNECT_BUYER_OAUTH_CLIENT_IDS'] = 'someone-else'

      get '/api/v3/store/connect/oauth/authorization', params: authorize_params, headers: customer_headers

      expect(response).to have_http_status(:not_found)
      expect(response.parsed_body.dig('error', 'message')).to eq('Unknown application.')
    end

    it 'answers 404 for an allow-listed client that belongs to another store' do
      other_store = create(:store)
      other_app = other_store.oauth_applications.create!(
        name: 'Other', redirect_uri: redirect_uri, confidential: false
      )
      ENV['CONNECT_BUYER_OAUTH_CLIENT_IDS'] = other_app.uid

      get '/api/v3/store/connect/oauth/authorization',
          params: authorize_params(client_id: other_app.uid), headers: customer_headers

      expect(response).to have_http_status(:not_found)
    end

    it 'refuses a plain PKCE challenge' do
      post '/api/v3/store/connect/oauth/authorization',
           params: authorize_params(code_challenge_method: 'plain', code_challenge: verifier),
           headers: customer_headers

      expect(response).to have_http_status(:unprocessable_content)
      expect(Spree::OauthAccessGrant.count).to eq(0)
    end

    it 'refuses a request with no PKCE challenge' do
      post '/api/v3/store/connect/oauth/authorization',
           params: authorize_params(code_challenge: nil, code_challenge_method: nil),
           headers: customer_headers

      expect(response).to have_http_status(:unprocessable_content)
      expect(Spree::OauthAccessGrant.count).to eq(0)
    end

    it 'refuses a redirect URI that is not registered for the client' do
      post '/api/v3/store/connect/oauth/authorization',
           params: authorize_params(redirect_uri: 'https://evil.example/callback'), headers: customer_headers

      expect(response).to have_http_status(:unprocessable_content)
      expect(Spree::OauthAccessGrant.count).to eq(0)
    end

    it 'gives the code a lifetime of 60 seconds at most' do
      grant_for_buyer!

      expect(Spree::OauthAccessGrant.last.expires_in).to eq(60)
    end

    it 'refuses an exchange once the 60 seconds have passed' do
      code = grant_for_buyer!

      travel 61.seconds do
        exchange(code)
      end

      expect(response).to have_http_status(:bad_request)
      expect(response.parsed_body['error']).to eq('invalid_grant')
    end

    it 'accepts a code only once' do
      code = grant_for_buyer!
      exchange(code)
      expect(response).to have_http_status(:ok)

      exchange(code)

      expect(response).to have_http_status(:bad_request)
      expect(response.parsed_body['error']).to eq('invalid_grant')
    end
  end
end
