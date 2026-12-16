require 'rails_helper'
require 'spree/api/testing_support/v3/base'

RSpec.describe 'Buyer MCP endpoint', type: :request do
  let!(:store) { create(:store, default: true) }
  let!(:api_key) { create(:api_key, :publishable, store: store) }
  let(:customer) { create(:customer) }
  let(:buyer_app) do
    store.oauth_applications.create!(name: 'Buyer Assistant', redirect_uri: 'http://localhost:3118/callback',
                                     confidential: false)
  end
  let(:store_resource) { 'http://www.example.com/api/v3/store' }
  let(:admin_resource) { 'http://www.example.com/api/v3/admin' }
  let!(:product) { create(:product_in_stock, status: 'active', name: 'Desk lamp') }
  let(:variant) { product.default_variant }

  let(:seller) { create(:seller, :approved, store: store) }
  let(:seller_role) { create(:role, name: 'Seller', resource: seller, permissions: %w[read_products read_orders]) }
  let(:seller_user) do
    create(:admin_user, :without_admin_role).tap { |user| seller.add_user(user, seller_role) }
  end

  def buyer_token(owner: customer, scopes: 'shop', resource: store_resource)
    Spree::OauthAccessToken.create!(application: buyer_app, resource_owner: owner, scopes: scopes,
                                    resource: resource, expires_in: 2.hours.to_i)
  end

  def bearer(token)
    { 'Authorization' => "Bearer #{token.plaintext_token}" }
  end

  let(:headers) { bearer(buyer_token) }

  def send_rpc(headers, method, params = {}, query = '')
    post "/api/v3/store/mcp#{query}",
         params: { jsonrpc: '2.0', id: 1, method: method, params: params },
         headers: headers,
         as: :json
  end

  def call_tool(headers, name, arguments = {}, query = '')
    send_rpc(headers, 'tools/call', { name: name, arguments: arguments }, query)
    JSON.parse(JSON.parse(response.body).dig('result', 'content', 0, 'text'))
  end

  def tool_names(headers, query = '')
    send_rpc(headers, 'tools/list', {}, query)
    JSON.parse(response.body).dig('result', 'tools').map { |tool| tool['name'] }
  end

  def expect_refused
    expect(response).to have_http_status(:unauthorized)
    expect(response.headers['WWW-Authenticate']).to include(
      'resource_metadata="http://www.example.com/.well-known/oauth-protected-resource/api/v3/store/mcp"', 'scope="shop"'
    )
    expect(JSON.parse(response.body).dig('error', 'code')).to eq(-32_001)
  end

  describe 'authentication' do
    it 'refuses a request with no token' do
      send_rpc({}, 'initialize')

      expect_refused
    end

    it 'accepts a token issued for the MCP address and one issued for the older store path' do
      mcp_token = buyer_token(resource: 'http://www.example.com/api/v3/store/mcp')

      send_rpc(bearer(mcp_token), 'tools/list')
      expect(response).to have_http_status(:ok)

      send_rpc(bearer(buyer_token), 'tools/list')
      expect(response).to have_http_status(:ok)
    end

    it 'shows a guide to a person who opens the address in a browser, and 405 to a stream client' do
      get '/api/v3/store/mcp', headers: { 'Accept' => 'text/html' }
      expect(response).to have_http_status(:ok)
      expect(response.body).to include('http://www.example.com/api/v3/store/mcp')

      get '/api/v3/store/mcp', headers: { 'Accept' => 'text/event-stream' }
      expect(response).to have_http_status(:method_not_allowed)
    end

    it 'refuses a staff OAuth token for the admin resource' do
      token = Spree::OauthAccessToken.create!(application: buyer_app, resource_owner: create(:admin_user),
                                              scopes: 'read_products', resource: admin_resource,
                                              expires_in: 2.hours.to_i)

      send_rpc(bearer(token), 'initialize')

      expect_refused
    end

    it 'refuses a seller API key' do
      key = ConnectMarket::SellerApiKey.create!(seller: seller, user: seller_user, name: 'Agent',
                                                scopes: %w[read_products])

      send_rpc(bearer(key), 'initialize')

      expect_refused
    end

    it 'refuses a seller JWT' do
      token = Spree::Api::V3::TestingSupport.generate_jwt(
        seller_user, audience: Spree::Api::V3::JwtAuthentication::JWT_AUDIENCE_SELLER
      )

      send_rpc({ 'Authorization' => "Bearer #{token}" }, 'initialize')

      expect_refused
    end

    it 'refuses a publishable key on its own' do
      send_rpc({ 'x-spree-api-key' => api_key.token }, 'tools/call', { name: 'list_orders', arguments: {} })

      expect_refused
    end

    it 'refuses a buyer token at the admin MCP endpoint' do
      post '/api/v3/admin/mcp', params: { jsonrpc: '2.0', id: 1, method: 'initialize', params: {} },
                                headers: headers, as: :json

      expect(response).to have_http_status(:unauthorized)
    end

    it 'refuses a buyer token at the seller MCP endpoint' do
      post '/api/v3/seller/mcp', params: { jsonrpc: '2.0', id: 1, method: 'initialize', params: {} },
                                 headers: headers, as: :json

      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe 'protocol' do
    it 'answers initialize with the shop server name and no-store caching' do
      send_rpc(headers, 'initialize',
               { protocolVersion: '2025-06-18', capabilities: {}, clientInfo: { name: 'spec', version: '1' } })

      expect(response).to have_http_status(:ok)
      expect(response.headers['Cache-Control']).to include('no-store')
      expect(JSON.parse(response.body).dig('result', 'serverInfo', 'name')).to eq('connect-market-shop')
    end

    it 'lists all twelve tools by default' do
      expect(tool_names(headers).sort).to eq(
        %w[add_to_cart checkout_link get_cart get_order get_product list_addresses list_categories
           list_orders remove_cart_item search_products set_delivery update_cart_item].sort
      )
    end

    it 'lists only the catalog tools for toolsets=catalog' do
      expect(tool_names(headers, '?toolsets=catalog').sort).to eq(%w[get_product list_categories search_products])
    end

    it 'hides every mutating tool when read only' do
      names = tool_names(headers, '?read_only=1')

      expect(names).to include('get_cart', 'search_products')
      expect(names).not_to include('add_to_cart', 'update_cart_item', 'remove_cart_item', 'set_delivery')
    end
  end

  describe 'tools' do
    it 'finds the product in the catalogue' do
      payload = call_tool(headers, 'search_products')

      expect(payload['products'].pluck('name')).to include('Desk lamp')
    end

    it 'adds to the cart, then shows the item with a string price' do
      call_tool(headers, 'add_to_cart', { variant_id: variant.prefixed_id, quantity: 2 })
      payload = call_tool(headers, 'get_cart')

      expect(payload.dig('cart', 'items').size).to eq(1)
      expect(payload.dig('cart', 'items', 0, 'quantity')).to eq(2)
      expect(payload.dig('cart', 'items', 0, 'price')).to be_a(String)
    end

    it 'returns a checkout link to the cart' do
      cart_id = call_tool(headers, 'add_to_cart', { variant_id: variant.prefixed_id }).dig('cart', 'id')
      payload = call_tool(headers, 'checkout_link')

      expect(payload['url']).to include('/checkout/', cart_id)
      expect(payload['note']).to eq('The buyer pays on this page.')
    end

    it 'lists only the buyer own orders' do
      mine = create(:completed_order_with_totals, customer: customer)
      theirs = create(:completed_order_with_totals, customer: create(:customer))

      numbers = call_tool(headers, 'list_orders').fetch('orders').pluck('number')

      expect(numbers).to include(mine.number)
      expect(numbers).not_to include(theirs.number)
    end

    it 'refuses a tool that toolsets did not offer' do
      send_rpc(headers, 'tools/call', { name: 'add_to_cart', arguments: { variant_id: variant.prefixed_id } },
               '?toolsets=catalog')

      expect(JSON.parse(response.body)).to have_key('error')
    end

    it 'refuses a mutating tool when read only' do
      send_rpc(headers, 'tools/call', { name: 'add_to_cart', arguments: { variant_id: variant.prefixed_id } },
               '?read_only=1')

      expect(JSON.parse(response.body)).to have_key('error')
    end

    it 'works for a customer whose email is synthetic' do
      no_email = create(:customer, email: "#{SecureRandom.hex(4)}@no-email.id.cnt.me")
      no_email_headers = bearer(buyer_token(owner: no_email))

      expect(call_tool(no_email_headers, 'search_products')['products'].pluck('name')).to include('Desk lamp')

      call_tool(no_email_headers, 'add_to_cart', { variant_id: variant.prefixed_id })
      expect(call_tool(no_email_headers, 'get_cart').dig('cart', 'items').size).to eq(1)
    end
  end
end
