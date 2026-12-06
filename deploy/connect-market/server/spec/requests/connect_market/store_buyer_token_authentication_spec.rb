require 'rails_helper'
require 'spree/api/testing_support/v3/base'

RSpec.describe 'Store API with buyer OAuth tokens', type: :request do
  include ActiveSupport::Testing::TimeHelpers

  let!(:store) { create(:store, default: true) }
  let(:api_key) { create(:api_key, :publishable, store: store) }
  let(:publishable_headers) { { 'x-spree-api-key' => api_key.token } }
  let(:customer) { create(:customer) }
  let(:buyer_app) do
    store.oauth_applications.create!(name: 'Buyer Assistant', redirect_uri: 'http://localhost:3118/callback',
                                     confidential: false)
  end
  let(:store_resource) { 'http://www.example.com/api/v3/store' }
  let(:admin_resource) { 'http://www.example.com/api/v3/admin' }

  def buyer_token(owner: customer, scopes: 'shop', resource: store_resource, expires_in: 2.hours.to_i)
    Spree::OauthAccessToken.create!(application: buyer_app, resource_owner: owner, scopes: scopes,
                                    resource: resource, expires_in: expires_in)
  end

  def buyer_headers(token)
    publishable_headers.merge('Authorization' => "Bearer #{token.plaintext_token}")
  end

  let(:token) { buyer_token }
  let(:headers) { buyer_headers(token) }

  describe 'a valid buyer token' do
    it 'reads the customer profile as the approving customer' do
      get '/api/v3/store/customers/me', headers: headers

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body['id']).to eq(customer.prefixed_id)
    end

    it 'lists the customer orders' do
      get '/api/v3/store/customers/me/orders', headers: headers

      expect(response).to have_http_status(:ok)
    end

    it 'creates a cart that belongs to the customer' do
      post '/api/v3/store/carts', params: { currency: store.default_currency }, headers: headers

      expect(response).to have_http_status(:created)
      expect(Spree::Cart.last.customer).to eq(customer)
    end

    it 'works for a customer without a real email' do
      no_email = create(:customer, email: "#{SecureRandom.hex(4)}@no-email.id.cnt.me")

      get '/api/v3/store/customers/me', headers: buyer_headers(buyer_token(owner: no_email))

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body['id']).to eq(no_email.prefixed_id)
    end
  end

  describe 'endpoints a buyer token cannot use' do
    it 'refuses to update the customer profile' do
      patch '/api/v3/store/customers/me', params: { first_name: 'Changed' }, headers: headers

      expect(response).to have_http_status(:forbidden)
      expect(response.parsed_body.dig('error', 'message')).to eq('This action is not available to connected apps.')
      expect(customer.reload.first_name).not_to eq('Changed')
    end

    it 'refuses to raise a data request' do
      post '/api/v3/store/customers/me/data_requests', params: { kind: 'erasure' }, headers: headers

      expect(response).to have_http_status(:forbidden)
    end

    it 'refuses the sign-in endpoints, which skip authentication' do
      post '/api/v3/store/auth/logout', headers: headers

      expect(response).to have_http_status(:forbidden)
    end
  end

  describe 'tokens that are not buyer tokens' do
    it 'refuses a token with the shop scope issued for the admin resource' do
      get '/api/v3/store/customers/me', headers: buyer_headers(buyer_token(resource: admin_resource, scopes: 'shop'))

      expect(response).to have_http_status(:unauthorized)
    end

    it 'refuses a staff OAuth token for the admin resource' do
      staff = create(:admin_user)
      staff_token = Spree::OauthAccessToken.create!(application: buyer_app, resource_owner: staff,
                                                    scopes: 'read_products', resource: admin_resource,
                                                    expires_in: 2.hours.to_i)

      get '/api/v3/store/customers/me', headers: buyer_headers(staff_token)

      expect(response).to have_http_status(:unauthorized)
    end

    it 'refuses a store-resource token owned by a staff user' do
      admin = create(:admin_user)

      get '/api/v3/store/customers/me', headers: buyer_headers(buyer_token(owner: admin))

      expect(response).to have_http_status(:unauthorized)
    end

    it 'refuses an expired token' do
      expired = buyer_token

      travel 3.hours do
        get '/api/v3/store/customers/me', headers: buyer_headers(expired)
      end

      expect(response).to have_http_status(:unauthorized)
    end

    it 'refuses a revoked token' do
      token.revoke

      get '/api/v3/store/customers/me', headers: headers

      expect(response).to have_http_status(:unauthorized)
    end

    it 'refuses a token without the shop scope' do
      get '/api/v3/store/customers/me', headers: buyer_headers(buyer_token(scopes: 'read_products'))

      expect(response).to have_http_status(:unauthorized)
    end

    it 'refuses a token of an erased customer' do
      customer.update!(anonymized_at: Time.current)

      get '/api/v3/store/customers/me', headers: headers

      expect(response).to have_http_status(:unauthorized)
    end

    it 'refuses a seller API key sent as a bearer token' do
      get '/api/v3/store/customers/me',
          headers: publishable_headers.merge('Authorization' => "Bearer csk_#{SecureRandom.hex(16)}")

      expect(response).to have_http_status(:unauthorized)
    end

    it 'refuses a seller JWT' do
      seller = create(:seller, :approved, store: store)
      seller_role = create(:role, name: 'Seller', resource: seller, permissions: %w[write_products])
      seller_user = create(:admin_user, :without_admin_role).tap { |user| seller.add_user(user, seller_role) }
      seller_token = Spree::Api::V3::TestingSupport.generate_jwt(
        seller_user, audience: Spree::Api::V3::JwtAuthentication::JWT_AUDIENCE_SELLER
      )

      get '/api/v3/store/customers/me',
          headers: publishable_headers.merge('Authorization' => "Bearer #{seller_token}")

      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe 'customer JWT sessions' do
    it 'still update the customer profile' do
      jwt_headers = publishable_headers.merge(
        'Authorization' => "Bearer #{Spree::Api::V3::TestingSupport.generate_jwt(customer)}"
      )

      patch '/api/v3/store/customers/me', params: { first_name: 'Ana' }, headers: jwt_headers

      expect(response).to have_http_status(:ok)
      expect(customer.reload.first_name).to eq('Ana')
    end
  end
end
