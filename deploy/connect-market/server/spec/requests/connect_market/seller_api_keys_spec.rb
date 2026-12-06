require 'rails_helper'
require 'spree/api/testing_support/v3/base'

RSpec.describe 'Seller API keys' do
  let!(:store) { create(:store, default: true) }
  let(:seller) { create(:seller, :approved, store: store) }
  let(:seller_user) { create(:admin_user, :without_admin_role).tap { |user| seller.add_user(user) } }
  let(:token) { Spree::Api::V3::TestingSupport.generate_jwt(seller_user, audience: Spree::Api::V3::JwtAuthentication::JWT_AUDIENCE_SELLER) }
  let(:headers) { { 'Authorization' => "Bearer #{token}", 'X-Spree-Seller-Id' => seller.prefixed_id } }

  def create_key(for_seller: seller, user: seller_user, name: 'Existing key')
    ConnectMarket::SellerApiKey.create!(seller: for_seller, user: user, name: name, scopes: ['read_products'])
  end

  describe 'GET /api/v3/seller/connect/api_keys' do
    it 'lists only this seller\'s keys, without tokens' do
      own = create_key(name: 'Own key')
      other_seller = create(:seller, :approved, store: store)
      other_user = create(:admin_user, :without_admin_role).tap { |user| other_seller.add_user(user) }
      create_key(for_seller: other_seller, user: other_user, name: 'Other key')

      get '/api/v3/seller/connect/api_keys', headers: headers

      expect(response).to have_http_status(:ok)
      data = JSON.parse(response.body)['data']
      expect(data.map { |item| item['id'] }).to eq([own.prefixed_id])
      expect(data.first.keys).not_to include('token', 'token_digest')
      expect(response.body).not_to include('token_digest')
    end

    it 'refuses a request made with an API key' do
      key = create_key

      get '/api/v3/seller/connect/api_keys', headers: headers.merge('Authorization' => "Bearer #{key.plaintext_token}")

      expect(response).to have_http_status(:forbidden)
    end

    it 'refuses a bearer value starting with csk_ even when it is not a live key' do
      get '/api/v3/seller/connect/api_keys', headers: headers.merge('Authorization' => 'Bearer csk_not_a_real_key')

      expect(response).to have_http_status(:forbidden)
    end

    it 'refuses a member whose role lacks the seller profile permission' do
      role = create(:role, name: 'Catalog only', resource: seller, permissions: %w[write_products])
      member = create(:admin_user, :without_admin_role).tap { |user| seller.add_user(user, role) }
      member_token = Spree::Api::V3::TestingSupport.generate_jwt(member, audience: Spree::Api::V3::JwtAuthentication::JWT_AUDIENCE_SELLER)

      get '/api/v3/seller/connect/api_keys', headers: headers.merge('Authorization' => "Bearer #{member_token}")

      expect(response).to have_http_status(:forbidden)
    end

    it 'refuses a request without a token' do
      get '/api/v3/seller/connect/api_keys', headers: { 'X-Spree-Seller-Id' => seller.prefixed_id }

      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe 'POST /api/v3/seller/connect/api_keys' do
    it 'creates a key and shows its token once' do
      post '/api/v3/seller/connect/api_keys', params: { name: 'Shop sync', scopes: ['read_products'] }, headers: headers, as: :json

      expect(response).to have_http_status(:created)
      body = JSON.parse(response.body)
      expect(body['token']).to start_with('csk_')
      expect(body['data']['id']).to start_with('skey_')
      expect(body['data']['status']).to eq('active')
      expect(body['data']).not_to include('token', 'token_digest')
    end

    it 'refuses a scope that does not exist' do
      post '/api/v3/seller/connect/api_keys', params: { name: 'Bad', scopes: ['manage_everything'] }, headers: headers, as: :json

      expect(response).to have_http_status(:unprocessable_content)
    end

    it 'refuses a key without a name' do
      post '/api/v3/seller/connect/api_keys', params: { scopes: ['read_products'] }, headers: headers, as: :json

      expect(response).to have_http_status(:unprocessable_content)
    end

    it 'refuses to create a key with a key' do
      key = create_key

      post '/api/v3/seller/connect/api_keys',
           params: { name: 'Chained', scopes: ['read_products'] },
           headers: headers.merge('Authorization' => "Bearer #{key.plaintext_token}"), as: :json

      expect(response).to have_http_status(:forbidden)
    end
  end

  describe 'DELETE /api/v3/seller/connect/api_keys/:id' do
    it 'revokes the key, keeps the row, and stops it authenticating' do
      key = create_key
      plaintext = key.plaintext_token
      expect(ConnectMarket::SellerApiKey.authenticate(plaintext)).to be_present

      delete "/api/v3/seller/connect/api_keys/#{key.prefixed_id}", headers: headers

      expect(response).to have_http_status(:no_content)
      expect(ConnectMarket::SellerApiKey.authenticate(plaintext)).to be_nil

      get '/api/v3/seller/connect/api_keys', headers: headers
      item = JSON.parse(response.body)['data'].find { |row| row['id'] == key.prefixed_id }
      expect(item['status']).to eq('revoked')
    end

    it 'returns 404 for another seller\'s key' do
      other_seller = create(:seller, :approved, store: store)
      other_user = create(:admin_user, :without_admin_role).tap { |user| other_seller.add_user(user) }
      other_key = create_key(for_seller: other_seller, user: other_user)

      delete "/api/v3/seller/connect/api_keys/#{other_key.prefixed_id}", headers: headers

      expect(response).to have_http_status(:not_found)
      expect(other_key.reload.revoked_at).to be_nil
    end
  end

  describe 'GET /api/v3/seller/connect/api_key_scopes' do
    it 'lists the scopes a seller key may hold' do
      get '/api/v3/seller/connect/api_key_scopes', headers: headers

      expect(response).to have_http_status(:ok)
      keys = JSON.parse(response.body)['data'].map { |row| row['key'] }
      expect(keys).to include('read_products')
      expect(keys).not_to be_empty
    end
  end
end
