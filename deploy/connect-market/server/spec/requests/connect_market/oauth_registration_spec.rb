require 'rails_helper'

RSpec.describe 'Dynamic client registration for apps that connect by address', type: :request do
  let!(:store) { create(:store, default: true) }
  let(:worker_callback) { 'https://my.worker.cnt.me/api/plugins/oauth/callback' }

  before { host! 'market.test' }

  def register(body)
    post '/oauth/register', params: body.to_json, headers: { 'Content-Type' => 'application/json' }
  end

  def valid_body(overrides = {})
    {
      client_name: 'ConnectWorker', redirect_uris: [worker_callback],
      grant_types: %w[authorization_code refresh_token], response_types: ['code'],
      token_endpoint_auth_method: 'none'
    }.merge(overrides)
  end

  describe 'discovery' do
    it 'names the registration endpoint in the authorization server metadata' do
      get '/.well-known/oauth-authorization-server'

      expect(response.parsed_body['registration_endpoint']).to eq('http://market.test/oauth/register')
      expect(response.parsed_body['code_challenge_methods_supported']).to eq(['S256'])
      expect(response.parsed_body['token_endpoint_auth_methods_supported']).to include('none')
    end

    %w[/.well-known/oauth-protected-resource /.well-known/oauth-protected-resource/mcp
       /.well-known/oauth-protected-resource/api/v3/store/mcp /api/v3/oauth/protected-resource/store].each do |path|
      it "serves the buyer MCP address as the resource at #{path}" do
        get path

        expect(response).to have_http_status(:ok)
        expect(response.parsed_body['resource']).to eq('http://market.test/api/v3/store/mcp')
        expect(response.parsed_body['authorization_servers']).not_to be_empty
        expect(response.parsed_body['scopes_supported']).to eq(['shop'])
      end
    end

    it 'serves the mark on a public address' do
      get '/api/v3/brand/connect-market-mark.svg'

      expect(response).to have_http_status(:ok)
      expect(response.media_type).to eq('image/svg+xml')
    end
  end

  describe 'POST /oauth/register' do
    it 'registers ConnectWorker as a public client with the shop scope' do
      register(valid_body)

      expect(response).to have_http_status(:created)
      body = response.parsed_body
      expect(body['client_id']).to be_present
      expect(body['client_secret']).to be_nil
      expect(body['redirect_uris']).to eq([worker_callback])
      expect(body['token_endpoint_auth_method']).to eq('none')
      application = Spree::OauthApplication.find_by!(uid: body['client_id'])
      expect(application.confidential).to be(false)
      expect(application.scopes.to_a).to eq(['shop'])
      expect(application.name).to eq('ConnectWorker')
    end

    it 'gives ConnectWorker one shared client however often it registers' do
      register(valid_body)
      first = response.parsed_body['client_id']
      register(valid_body(client_name: 'Something else'))

      expect(response.parsed_body['client_id']).to eq(first)
      expect(response.parsed_body['client_name']).to eq('ConnectWorker')
    end

    it 'allows a loopback callback on any port, for the desktop app' do
      %w[http://localhost:41234/cb http://127.0.0.1:5000/callback http://[::1]:7777/callback].each do |uri|
        register(valid_body(client_name: 'ConnectWorker Desktop', redirect_uris: [uri]))

        expect(response).to have_http_status(:created), uri
        expect(response.parsed_body['client_name']).to eq('ConnectWorker Desktop (on this computer)')
      end
    end

    it 'never lets a loopback app name itself ConnectWorker on the consent page' do
      register(valid_body(redirect_uris: ['http://localhost:1/cb']))

      expect(response.parsed_body['client_name']).not_to eq('ConnectWorker')
    end

    {
      'a foreign https host' => 'https://evil.example/callback',
      'a similar host' => 'https://my.worker.cnt.me.evil.example/api/plugins/oauth/callback',
      'another path on the right host' => 'https://my.worker.cnt.me/other',
      'a prefix of the right address' => 'https://my.worker.cnt.me/api/plugins/oauth/callback/x',
      'plain http on the right host' => 'http://my.worker.cnt.me/api/plugins/oauth/callback',
      'a custom scheme' => 'cursor://anysphere.cursor-mcp/oauth/callback'
    }.each do |label, uri|
      it "refuses #{label}" do
        register(valid_body(redirect_uris: [uri]))

        expect(response).to have_http_status(:bad_request)
        expect(response.parsed_body['error']).to eq('invalid_redirect_uri')
        expect(Spree::OauthApplication.count).to eq(0)
      end
    end

    it 'refuses a client that wants a secret' do
      register(valid_body(token_endpoint_auth_method: 'client_secret_basic'))

      expect(response).to have_http_status(:bad_request)
      expect(response.parsed_body['error']).to eq('invalid_client_metadata')
    end

    it 'refuses a grant type other than code and refresh' do
      register(valid_body(grant_types: ['client_credentials']))

      expect(response).to have_http_status(:bad_request)
    end

    it 'refuses a body that is not JSON' do
      post '/oauth/register', params: 'nope', headers: { 'Content-Type' => 'application/json' }

      expect(response).to have_http_status(:bad_request)
      expect(response.parsed_body['error']).to eq('invalid_client_metadata')
    end

    it 'refuses an empty list of callbacks' do
      register(valid_body(redirect_uris: []))

      expect(response).to have_http_status(:bad_request)
    end
  end

  describe 'what a registered client can do' do
    let(:customer) { create(:customer) }
    let(:api_key) { create(:api_key, :publishable, store: store) }
    let(:customer_headers) do
      require 'spree/api/testing_support/v3/base'
      { 'x-spree-api-key' => api_key.token,
        'Authorization' => "Bearer #{Spree::Api::V3::TestingSupport.generate_jwt(customer)}" }
    end
    let(:verifier) { SecureRandom.urlsafe_base64(48) }
    let(:challenge) { Base64.urlsafe_encode64(Digest::SHA256.digest(verifier), padding: false) }
    let(:resource) { 'https://market.test/api/v3/store/mcp' }

    around do |example|
      previous = ENV.to_h.slice('SPREE_HOST', 'CONNECT_STOREFRONT_URL')
      ENV['SPREE_HOST'] = 'market.test'
      ENV['CONNECT_STOREFRONT_URL'] = 'https://store.test'
      example.run
    ensure
      %w[SPREE_HOST CONNECT_STOREFRONT_URL].each { |key| ENV.delete(key) }
      ENV.update(previous)
    end

    def authorize_params(client_id)
      { client_id: client_id, redirect_uri: worker_callback, response_type: 'code', state: 's1',
        code_challenge: challenge, code_challenge_method: 'S256', resource: resource,
        scope: 'shop read_orders' }
    end

    it 'signs a person in end to end and calls the buyer MCP with a token for the MCP address' do
      require 'spree/api/testing_support/v3/base'
      register(valid_body)
      client_id = response.parsed_body['client_id']

      get '/oauth/authorize', params: authorize_params(client_id)
      expect(response.location).to start_with('https://store.test/ru/ru/account/agents/authorize?')

      get '/api/v3/store/connect/oauth/authorization', params: authorize_params(client_id), headers: customer_headers
      expect(response.parsed_body).to include('client_name' => 'ConnectWorker', 'resource' => resource)

      post '/api/v3/store/connect/oauth/authorization', params: authorize_params(client_id), headers: customer_headers
      expect(response).to have_http_status(:ok)
      code = Rack::Utils.parse_query(URI.parse(response.parsed_body['redirect_uri']).query)['code']

      post '/oauth/token', params: { grant_type: 'authorization_code', code: code, redirect_uri: worker_callback,
                                     client_id: client_id, code_verifier: verifier, resource: resource }
      expect(response).to have_http_status(:ok)
      expect(response.parsed_body['refresh_token']).to be_present
      access_token = response.parsed_body['access_token']
      expect(Spree::OauthAccessToken.last.scopes.to_s).to eq('shop')
      expect(Spree::OauthAccessToken.last.resource).to eq(resource)

      post '/api/v3/store/mcp', params: { jsonrpc: '2.0', id: 1, method: 'tools/list' }.to_json,
                                headers: { 'Authorization' => "Bearer #{access_token}", 'Content-Type' => 'application/json' }
      expect(response).to have_http_status(:ok)
    end

    it 'never reaches the staff consent screen' do
      register(valid_body)
      client_id = response.parsed_body['client_id']

      get '/api/v3/admin/oauth/authorization',
          params: authorize_params(client_id).merge(resource: 'https://market.test/api/v3/admin', scope: 'read_orders'),
          headers: customer_headers

      expect(response).not_to have_http_status(:ok)
    end
  end
end
