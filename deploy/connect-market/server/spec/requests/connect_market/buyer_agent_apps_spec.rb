require 'rails_helper'
require 'spree/api/testing_support/v3/base'

RSpec.describe 'Buyer connected AI apps', type: :request do
  include ActiveSupport::Testing::TimeHelpers

  let!(:store) { create(:store, default: true) }
  let(:api_key) { create(:api_key, :publishable, store: store) }
  let(:publishable_headers) { { 'x-spree-api-key' => api_key.token } }
  let(:customer) { create(:customer) }
  let(:other_customer) { create(:customer) }
  let(:customer_headers) do
    publishable_headers.merge(
      'Authorization' => "Bearer #{Spree::Api::V3::TestingSupport.generate_jwt(customer)}"
    )
  end
  let(:buyer_app) do
    store.oauth_applications.create!(name: 'Claude (buyers)', redirect_uri: 'http://localhost:3118/callback',
                                     confidential: false)
  end
  let(:other_app) do
    store.oauth_applications.create!(name: 'Other assistant', redirect_uri: 'http://localhost:3119/callback',
                                     confidential: false)
  end
  let(:store_resource) { 'http://www.example.com/api/v3/store' }
  let(:admin_resource) { 'http://www.example.com/api/v3/admin' }

  def buyer_token(owner: customer, application: buyer_app, resource: store_resource, **attributes)
    Spree::OauthAccessToken.create!(
      { application: application, resource_owner: owner, scopes: 'shop', resource: resource,
        expires_in: 2.hours.to_i }.merge(attributes)
    )
  end

  def buyer_headers(token)
    publishable_headers.merge('Authorization' => "Bearer #{token.plaintext_token}")
  end

  def app_ids_in_list
    response.parsed_body['data'].map { |row| row['id'] }
  end

  describe 'without a signed-in customer' do
    it 'refuses the list and the revoke with 401' do
      get '/api/v3/store/connect/agent_apps', headers: publishable_headers
      expect(response).to have_http_status(:unauthorized)

      delete "/api/v3/store/connect/agent_apps/#{buyer_app.prefixed_id}", headers: publishable_headers
      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe 'GET /api/v3/store/connect/agent_apps' do
    it 'lists an app once with its live buyer token and sends no-store' do
      buyer_token
      buyer_token(created_at: 1.hour.ago)

      get '/api/v3/store/connect/agent_apps', headers: customer_headers

      expect(response).to have_http_status(:ok)
      expect(response.headers['Cache-Control']).to eq('private, no-store')
      expect(app_ids_in_list).to eq([buyer_app.prefixed_id])
      row = response.parsed_body['data'].first
      expect(row['id']).to start_with('oauthapp_')
      expect(row['name']).to eq('Claude (buyers)')
      expect(row['scopes']).to eq(['shop'])
      expect(row['connected_at']).to be_present
      expect(row['last_used_at']).to be_present
    end

    it 'keeps an app whose access token expired while its refresh token is still live' do
      buyer_token(created_at: 3.hours.ago, expires_in: 1.hour.to_i, refresh_token: SecureRandom.urlsafe_base64(32))

      get '/api/v3/store/connect/agent_apps', headers: customer_headers

      expect(app_ids_in_list).to eq([buyer_app.prefixed_id])
    end

    it 'does not list an app with only revoked or expired tokens' do
      buyer_token(revoked_at: 1.minute.ago)
      buyer_token(application: other_app, created_at: 3.hours.ago, expires_in: 1.hour.to_i)

      get '/api/v3/store/connect/agent_apps', headers: customer_headers

      expect(response.parsed_body['data']).to be_empty
    end

    it 'does not list tokens of other customers' do
      buyer_token(owner: other_customer)

      get '/api/v3/store/connect/agent_apps', headers: customer_headers

      expect(response.parsed_body['data']).to be_empty
    end

    it 'does not list tokens for the admin resource' do
      buyer_token(resource: admin_resource)

      get '/api/v3/store/connect/agent_apps', headers: customer_headers

      expect(response.parsed_body['data']).to be_empty
    end

    it 'does not list apps of another store' do
      other_store = create(:store)
      foreign_app = other_store.oauth_applications.create!(name: 'Foreign', redirect_uri: 'http://localhost:3120/callback',
                                                           confidential: false)
      buyer_token(application: foreign_app)

      get '/api/v3/store/connect/agent_apps', headers: customer_headers

      expect(response.parsed_body['data']).to be_empty
    end
  end

  describe 'DELETE /api/v3/store/connect/agent_apps/:id' do
    it 'revokes every token and unused grant of this customer for the app, and nothing else' do
      access = buyer_token(refresh_token: SecureRandom.urlsafe_base64(32))
      grant = Spree::OauthAccessGrant.create!(application: buyer_app, resource_owner: customer,
                                              token: SecureRandom.hex(32), expires_in: 600, scopes: 'shop',
                                              redirect_uri: buyer_app.redirect_uri)
      other_customer_token = buyer_token(owner: other_customer)

      delete "/api/v3/store/connect/agent_apps/#{buyer_app.prefixed_id}", headers: customer_headers

      expect(response).to have_http_status(:no_content)
      expect(response.body).to be_empty
      expect(access.reload.revoked_at).to be_present
      expect(grant.reload.revoked_at).to be_present
      expect(other_customer_token.reload.revoked_at).to be_nil
    end

    it 'makes the revoked buyer token stop working on the store MCP endpoint' do
      token = buyer_token

      delete "/api/v3/store/connect/agent_apps/#{buyer_app.prefixed_id}", headers: customer_headers
      post '/api/v3/store/mcp', params: { jsonrpc: '2.0', id: 1, method: 'tools/list' }.to_json,
                                headers: buyer_headers(token).merge('Content-Type' => 'application/json')

      expect(response).to have_http_status(:unauthorized)
    end

    it 'answers 404 for an unknown id, another store app, or an app this customer never connected' do
      delete '/api/v3/store/connect/agent_apps/oauthapp_unknown', headers: customer_headers
      expect(response).to have_http_status(:not_found)

      foreign_app = create(:store).oauth_applications.create!(name: 'Foreign',
                                                              redirect_uri: 'http://localhost:3120/callback',
                                                              confidential: false)
      buyer_token(application: foreign_app)
      delete "/api/v3/store/connect/agent_apps/#{foreign_app.prefixed_id}", headers: customer_headers
      expect(response).to have_http_status(:not_found)

      delete "/api/v3/store/connect/agent_apps/#{other_app.prefixed_id}", headers: customer_headers
      expect(response).to have_http_status(:not_found)
    end
  end

  describe 'a buyer OAuth token' do
    it 'gets 403 on both endpoints' do
      token = buyer_token

      get '/api/v3/store/connect/agent_apps', headers: buyer_headers(token)
      expect(response).to have_http_status(:forbidden)

      delete "/api/v3/store/connect/agent_apps/#{buyer_app.prefixed_id}", headers: buyer_headers(token)
      expect(response).to have_http_status(:forbidden)
      expect(token.reload.revoked_at).to be_nil
    end
  end
end
