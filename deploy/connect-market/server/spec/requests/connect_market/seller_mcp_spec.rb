require 'rails_helper'
require 'spree/api/testing_support/v3/base'

RSpec.describe 'Seller MCP endpoint', type: :request do
  let!(:store) { create(:store, default: true) }
  let(:seller) { create(:seller, :approved, store: store) }
  let(:other_seller) { create(:seller, :approved, store: store) }
  let(:seller_role) do
    create(:role, name: 'Seller', resource: seller,
                  permissions: %w[read_products write_products read_orders write_fulfillments])
  end
  let(:seller_user) do
    create(:admin_user, :without_admin_role).tap { |user| seller.add_user(user, seller_role) }
  end

  let(:full_scopes) { %w[read_products write_products read_orders write_fulfillments] }

  def create_key(scopes: full_scopes)
    ConnectMarket::SellerApiKey.create!(seller: seller, user: seller_user, name: 'Agent', scopes: scopes)
  end

  def key_headers(key, seller_header: seller.prefixed_id)
    headers = { 'Authorization' => "Bearer #{key.plaintext_token}" }
    headers['X-Spree-Seller-Id'] = seller_header if seller_header
    headers
  end

  def send_rpc(headers, method, params = {}, query = '')
    post "/api/v3/seller/mcp#{query}",
         params: { jsonrpc: '2.0', id: 1, method: method, params: params },
         headers: headers,
         as: :json
  end

  def call_tool(headers, name, arguments = {})
    send_rpc(headers, 'tools/call', name: name, arguments: arguments)
    JSON.parse(JSON.parse(response.body).dig('result', 'content', 0, 'text'))
  end

  def tool_names(headers, query = '')
    send_rpc(headers, 'tools/list', {}, query)
    JSON.parse(response.body).dig('result', 'tools').map { |tool| tool['name'] }
  end

  def expect_refused(status)
    expect(response).to have_http_status(status)
    expect(JSON.parse(response.body).dig('error', 'code')).to eq(-32_001)
  end

  describe 'authentication' do
    it 'refuses a request with no key' do
      send_rpc({}, 'initialize')

      expect_refused(:unauthorized)
    end

    it 'refuses a revoked key' do
      key = create_key
      key.revoke!(by: seller_user)

      send_rpc(key_headers(key), 'initialize')

      expect_refused(:unauthorized)
    end

    it 'refuses a staff OAuth access token' do
      application = store.oauth_applications.create!(name: 'Staff app', redirect_uri: 'https://example.com/callback',
                                                     confidential: false)
      token = Spree::OauthAccessToken.create!(
        application: application, resource_owner: create(:admin_user), scopes: ['read_products'],
        expires_in: 3600, resource: 'http://www.example.com/api/v3/admin/mcp'
      ).plaintext_token

      send_rpc({ 'Authorization' => "Bearer #{token}", 'X-Spree-Seller-Id' => seller.prefixed_id }, 'initialize')

      expect_refused(:unauthorized)
    end

    it 'refuses a store JWT' do
      token = Spree::Api::V3::TestingSupport.generate_jwt(
        seller_user, audience: Spree::Api::V3::JwtAuthentication::JWT_AUDIENCE_STORE
      )

      send_rpc({ 'Authorization' => "Bearer #{token}", 'X-Spree-Seller-Id' => seller.prefixed_id }, 'initialize')

      expect_refused(:unauthorized)
    end

    it 'refuses a publishable key' do
      token = Spree::ApiKey.create!(name: 'Storefront', key_type: 'publishable', store: store).plaintext_token

      send_rpc({ 'Authorization' => "Bearer #{token}", 'X-Spree-Seller-Id' => seller.prefixed_id }, 'initialize')

      expect_refused(:unauthorized)
    end

    it 'refuses a secret key' do
      token = Spree::ApiKey.create!(name: 'Server', key_type: 'secret', store: store,
                                    scopes: %w[read_products]).plaintext_token

      send_rpc({ 'Authorization' => "Bearer #{token}", 'X-Spree-Seller-Id' => seller.prefixed_id }, 'initialize')

      expect_refused(:unauthorized)
    end

    it 'refuses a header that names another seller' do
      key = create_key

      send_rpc(key_headers(key, seller_header: other_seller.prefixed_id), 'initialize')

      expect(response).to have_http_status(:forbidden)
      expect(JSON.parse(response.body).dig('error', 'message')).to eq('This key belongs to another seller.')
    end
  end

  describe 'protocol' do
    it 'answers initialize with the server name' do
      key = create_key

      send_rpc(key_headers(key), 'initialize',
               protocolVersion: '2025-06-18', capabilities: {}, clientInfo: { name: 'spec', version: '1' })

      expect(response).to have_http_status(:ok)
      expect(JSON.parse(response.body).dig('result', 'serverInfo', 'name')).to eq('connect-market-seller')
    end

    it 'lists every tool the full key allows' do
      key = create_key

      expect(tool_names(key_headers(key))).to include('list_products', 'create_product', 'fulfill_order', 'list_orders')
    end

    it 'hides the write tools from a read-only key' do
      key = create_key(scopes: %w[read_products])
      names = tool_names(key_headers(key))

      expect(names).to include('list_products', 'get_product')
      expect(names).not_to include('create_product', 'update_product', 'fulfill_order')
    end

    it 'hides create_product for ?read_only=1' do
      names = tool_names(key_headers(create_key), '?read_only=1')

      expect(names).not_to include('create_product')
    end
  end

  describe 'tools' do
    it 'lists only this seller products' do
      key = create_key
      mine = create(:product, name: 'Own mug', seller: seller, store: store)
      create(:product, name: 'Other mug', seller: other_seller, store: store)

      result = call_tool(key_headers(key), 'list_products')

      expect(result['products'].map { |product| product['id'] }).to eq([mine.prefixed_id])
      expect(result['products'].first.keys).to include('id', 'name', 'status', 'price')
    end

    it 'creates a product owned by this seller' do
      key = create_key(scopes: %w[write_products])

      result = call_tool(key_headers(key), 'create_product',
                         name: 'Hand-thrown mug', price: '24.00', currency: 'USD')

      expect(result['product']['name']).to eq('Hand-thrown mug')
      expect(Spree::Product.find_by!(name: 'Hand-thrown mug').seller_id).to eq(seller.id)
    end

    it 'lists orders for this seller' do
      key = create_key

      result = call_tool(key_headers(key), 'list_orders')

      expect(result['orders']).to eq([])
    end
  end
end
