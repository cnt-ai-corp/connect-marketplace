require 'rails_helper'
require 'spree/api/testing_support/v3/base'

RSpec.describe 'Seller API with seller API keys', type: :request do
  let!(:store) { create(:store, default: true) }
  let(:seller) { create(:seller, :approved, store: store) }
  let(:seller_role) { create(:role, name: 'Seller', resource: seller, permissions: %w[write_products read_products]) }
  let(:seller_user) do
    create(:admin_user, :without_admin_role).tap { |user| seller.add_user(user, seller_role) }
  end

  def create_key(scopes: %w[read_products], **attrs)
    ConnectMarket::SellerApiKey.create!({ seller: seller, user: seller_user, name: 'CI', scopes: scopes }.merge(attrs))
  end

  def key_headers(key, seller_header: seller.prefixed_id)
    headers = { 'Authorization' => "Bearer #{key.plaintext_token}" }
    headers['X-Spree-Seller-Id'] = seller_header if seller_header
    headers
  end

  let(:product_body) { { name: 'Hand-thrown mug', prices: [{ amount: '24.00', currency: 'USD' }] } }

  describe 'a read scope' do
    it 'lists the catalogue and records when the key was last used' do
      key = create_key

      get '/api/v3/seller/products', headers: key_headers(key)

      expect(response).to have_http_status(:ok)
      expect(key.reload.last_used_at).to be_present
    end

    it 'cannot create a product' do
      key = create_key

      post '/api/v3/seller/products', params: product_body, headers: key_headers(key), as: :json

      expect(response).to have_http_status(:forbidden)
    end

    it 'still works without the seller header, because the key implies the seller' do
      key = create_key

      get '/api/v3/seller/products', headers: key_headers(key, seller_header: nil)

      expect(response).to have_http_status(:ok)
    end
  end

  describe 'a write scope' do
    it 'creates a product for the key seller when the owner role allows it' do
      key = create_key(scopes: %w[write_products])

      post '/api/v3/seller/products', params: product_body, headers: key_headers(key), as: :json

      expect(response).to have_http_status(:created)
      expect(JSON.parse(response.body)['name']).to eq('Hand-thrown mug')
    end
  end

  describe 'keys that no longer work' do
    it 'refuses a revoked key' do
      key = create_key
      key.revoke!(by: seller_user)

      get '/api/v3/seller/products', headers: key_headers(key)

      expect(response).to have_http_status(:unauthorized)
    end

    it 'refuses an expired key' do
      key = create_key
      key.update_column(:expires_at, 1.minute.ago)

      get '/api/v3/seller/products', headers: key_headers(key)

      expect(response).to have_http_status(:unauthorized)
    end

    it 'refuses a key whose user was removed from the seller' do
      key = create_key
      Spree::RoleUser.where(user: seller_user).destroy_all

      get '/api/v3/seller/products', headers: key_headers(key)

      expect(response).to have_http_status(:unauthorized)
    end

    it 'refuses a malformed key without echoing it back' do
      get '/api/v3/seller/products', headers: { 'Authorization' => 'Bearer csk_garbage' }

      expect(response).to have_http_status(:unauthorized)
      expect(response.body).not_to include('csk_garbage')
    end
  end

  describe 'seller scope' do
    it 'refuses a header naming another seller the owner also belongs to' do
      other_seller = create(:seller, :approved, store: store)
      other_role = create(:role, name: 'Seller', resource: other_seller, permissions: %w[read_products])
      other_seller.add_user(seller_user, other_role)
      key = create_key

      get '/api/v3/seller/products', headers: key_headers(key, seller_header: other_seller.prefixed_id)

      expect(response).to have_http_status(:forbidden)
    end
  end

  describe 'refused areas' do
    it 'refuses the account and team endpoints' do
      key = create_key

      get '/api/v3/seller/me', headers: key_headers(key)
      expect(response).to have_http_status(:forbidden)

      get '/api/v3/seller/team', headers: key_headers(key)
      expect(response).to have_http_status(:forbidden)
    end
  end

  describe 'panel sessions' do
    it 'still accept a seller JWT' do
      token = Spree::Api::V3::TestingSupport.generate_jwt(
        seller_user, audience: Spree::Api::V3::JwtAuthentication::JWT_AUDIENCE_SELLER
      )

      get '/api/v3/seller/products', headers: { 'Authorization' => "Bearer #{token}", 'X-Spree-Seller-Id' => seller.prefixed_id }

      expect(response).to have_http_status(:ok)
    end
  end
end
