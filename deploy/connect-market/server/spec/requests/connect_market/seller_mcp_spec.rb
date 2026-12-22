require 'rails_helper'
require 'spree/api/testing_support/v3/base'

RSpec.describe 'Seller MCP endpoint', type: :request do
  let!(:store) { create(:store, default: true) }
  let(:seller) { create(:seller, :approved, store: store) }
  let(:other_seller) { create(:seller, :approved, store: store) }
  let(:seller_role) do
    create(:role, name: 'Seller', resource: seller,
                  permissions: %w[read_products write_products read_orders write_fulfillments
                                  read_stock read_seller_profile write_seller_profile])
  end
  let(:seller_user) do
    create(:admin_user, :without_admin_role).tap { |user| seller.add_user(user, seller_role) }
  end

  let(:full_scopes) do
    %w[read_products write_products read_orders write_fulfillments read_stock read_seller_profile write_seller_profile]
  end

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

  def call_tool_error(headers, name, arguments = {})
    send_rpc(headers, 'tools/call', name: name, arguments: arguments)
    result = JSON.parse(response.body).fetch('result')
    expect(result['isError']).to be(true)
    result.dig('content', 0, 'text')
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
      names = tool_names(key_headers(key))

      expect(names).to include('list_products', 'create_product', 'fulfill_order', 'list_orders')
      expect(names).to include('list_catalog_options', 'update_variant', 'create_photo_upload', 'add_photo', 'remove_photo')
      expect(names).to include('get_site', 'update_site', 'save_section', 'place_product')
      expect(names.size).to eq(17)
    end

    it 'hides the write tools from a read-only key' do
      key = create_key(scopes: %w[read_products])
      names = tool_names(key_headers(key))

      expect(names).to include('list_products', 'get_product', 'list_catalog_options')
      expect(names).not_to include('create_product', 'update_product', 'fulfill_order', 'update_variant',
                                   'add_photo', 'remove_photo', 'update_site', 'save_section', 'place_product')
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

    it 'lists the order fields a seller needs, with the code from a site order' do
      key = create_key
      order = create(:completed_order_with_totals, store: store, seller: seller, customer_note: 'Сайт movlaev.example.test, ABC123, WhatsApp')

      result = call_tool(key_headers(key), 'list_orders')

      expect(result['orders'].first).to include(
        'id' => order.prefixed_id, 'number' => order.number, 'status' => 'placed',
        'customer_note' => 'Сайт movlaev.example.test, ABC123, WhatsApp'
      )
      expect(result['orders'].first['total']).to be_a(String)
      expect(result['orders'].first.keys).to include('payment_status', 'fulfillment_status', 'completed_at')
      expect(result['orders'].first).not_to have_key('state')
    end

    context 'with variants and photos' do
      let(:key) { create_key(scopes: %w[write_products read_products read_stock]) }
      let(:headers) { key_headers(key) }

      def create_two_variant_mug
        create(:stock_location, seller: seller, default: true)
        size = create(:option_type, :size)
        create(:option_value, option_type: size, name: 'L', label: 'L')
        create(:option_value, option_type: size, name: 'M', label: 'M')

        result = call_tool(headers, 'create_product', name: 'Mug', price: '24.00', currency: 'USD',
                           variants: [{ options: { size: 'L' }, stock: 5 }, { options: { size: 'M' }, stock: 3 }])
        expect(result['product']).to be_present
        Spree::Product.find_by!(name: 'Mug')
      end

      it 'creates a product with two variants, each with its price and stock' do
        mug = create_two_variant_mug

        expect(mug.seller_id).to eq(seller.id)
        expect(mug.variants.count).to eq(2)
        expect(Spree::Price.where(variant: mug.variants, currency: 'USD').pluck(:amount).map(&:to_f)).to match_array([24.0, 24.0])
        expect(Spree::StockItem.where(variant: mug.variants).pluck(:count_on_hand)).to match_array([5, 3])
      end

      it 'changes the price of one variant and leaves the other as it was' do
        mug = create_two_variant_mug
        first, second = mug.variants.order(:id).to_a

        result = call_tool(headers, 'update_variant', product_id: mug.prefixed_id,
                           variant_id: first.prefixed_id, price: '30.00', currency: 'USD')

        expect(result['variant_id']).to eq(first.prefixed_id)
        expect(Spree::Price.find_by!(variant: first, currency: 'USD').amount.to_f).to eq(30.0)
        expect(Spree::Price.find_by!(variant: second, currency: 'USD').amount.to_f).to eq(24.0)
      end

      it 'changes the stock of one warehouse and the price of one currency, and keeps the rest' do
        mug = create_two_variant_mug
        first = mug.variants.order(:id).first
        default_location = seller.stock_locations.find_by!(default: true)
        elsewhere = create(:stock_location, seller: seller, default: false)
        create(:stock_item, variant: first, stock_location: elsewhere, count_on_hand: 4, backorderable: false,
                            adjust_count_on_hand: false)
        create(:price_eur, variant: first, amount: 20)
        Spree::Price.find_by!(variant: first, currency: 'USD').update!(compare_at_amount: 40)

        call_tool(headers, 'update_variant', product_id: mug.prefixed_id, variant_id: first.prefixed_id, stock: 9)
        call_tool(headers, 'update_variant', product_id: mug.prefixed_id, variant_id: first.prefixed_id,
                  price: '30.00', currency: 'USD')

        expect(Spree::StockItem.find_by!(variant: first, stock_location: default_location).count_on_hand).to eq(9)
        other_level = Spree::StockItem.find_by!(variant: first, stock_location: elsewhere)
        expect([other_level.count_on_hand, other_level.backorderable]).to eq([4, false])
        expect(Spree::Price.find_by!(variant: first, currency: 'EUR').amount.to_f).to eq(20.0)
        usd = Spree::Price.find_by!(variant: first, currency: 'USD')
        expect([usd.amount.to_f, usd.compare_at_amount.to_f]).to eq([30.0, 40.0])
      end

      it 'lists the photo ids in get_product, removes one photo, and refuses a photo of another seller' do
        product = create(:product, name: 'Own mug', seller: seller, store: store)
        photo = create(:media, viewable: product)
        keep = create(:media, viewable: product)
        other = create(:product, name: 'Other mug', seller: other_seller, store: store)
        other_photo = create(:media, viewable: other)

        view = call_tool(headers, 'get_product', id: product.prefixed_id)
        expect(view['media'].map { |media| media['id'] }).to include(photo.prefixed_id, keep.prefixed_id)

        result = call_tool(headers, 'remove_photo', product_id: product.prefixed_id, media_id: photo.prefixed_id)
        expect(result).to eq('removed' => photo.prefixed_id)
        expect(Spree::Media.find_by(id: photo.id)).to be_nil
        expect(Spree::Media.find_by(id: keep.id)).to be_present

        message = call_tool_error(headers, 'remove_photo', product_id: other.prefixed_id, media_id: other_photo.prefixed_id)
        expect(message).to be_present
        expect(Spree::Media.find_by(id: other_photo.id)).to be_present

        message = call_tool_error(headers, 'remove_photo', product_id: product.prefixed_id, media_id: other_photo.prefixed_id)
        expect(message).to be_present
        expect(Spree::Media.find_by(id: other_photo.id)).to be_present
      end

      it 'refuses an update_product that carries variants, and changes nothing' do
        mug = create_two_variant_mug

        message = call_tool_error(headers, 'update_product', id: mug.prefixed_id,
                                  attributes: { variants: [{ options: { size: 'L' } }] })

        expect(message).to include('update_variant')
        expect(mug.reload.variants.count).to eq(2)
      end

      it 'refuses an option name the marketplace does not define' do
        create(:stock_location, seller: seller, default: true)

        message = call_tool_error(headers, 'create_product', name: 'Vase', price: '10.00',
                                  variants: [{ options: { size: 'XXL' } }])

        expect(message).to be_present
        expect(Spree::Product.find_by(name: 'Vase')).to be_nil
      end
    end

    context 'with a simple product' do
      let(:key) { create_key(scopes: %w[write_products read_products read_stock]) }
      let(:headers) { key_headers(key) }

      it 'creates it with one price, then changes its price and stock by the variant id from get_product' do
        location = create(:stock_location, seller: seller, default: true)

        created = call_tool(headers, 'create_product', name: 'Soap', price: '5.00', currency: 'USD')
        product = Spree::Product.find_by!(name: 'Soap')
        variant = product.variants.first

        expect(created['product']['status']).to eq('draft')
        view = call_tool(headers, 'get_product', id: product.prefixed_id)
        expect(view['variants'].map { |item| item['id'] }).to eq([variant.prefixed_id])

        call_tool(headers, 'update_variant', product_id: product.prefixed_id, variant_id: view['variants'].first['id'],
                  price: '6.50', currency: 'USD', stock: 12)

        expect(Spree::Price.find_by!(variant: variant, currency: 'USD').amount.to_f).to eq(6.5)
        expect(Spree::StockItem.find_by!(variant: variant, stock_location: location).count_on_hand).to eq(12)
      end
    end

    context 'when a product goes on sale' do
      let(:key) { create_key(scopes: %w[write_products read_products]) }
      let(:headers) { key_headers(key) }

      before { ConnectMarket::SellerSites::Provision.call(seller: seller, domain: 'shop.example', code: 'shop') }

      it 'is a draft when created, and on this shop site only, not the main channel, once set active' do
        created = call_tool(headers, 'create_product', name: 'Kettle', price: '40.00', currency: 'USD')
        product = Spree::Product.find_by!(name: 'Kettle')
        site_channel = ConnectMarket::SellerSite.for_seller(seller).channel

        expect(created['product']['status']).to eq('draft')

        call_tool(headers, 'set_product_status', id: product.prefixed_id, status: 'active')

        expect(product.reload).to be_active
        expect(product.product_publications.pluck(:channel_id)).to eq([site_channel.id])
        expect(product.product_publications.where(channel: store.default_channel)).to be_empty
      end
    end

    context 'with a site' do
      let(:key) { create_key(scopes: %w[write_products read_seller_profile write_seller_profile]) }
      let(:headers) { key_headers(key) }

      before { ConnectMarket::SellerSites::Provision.call(seller: seller, domain: 'shop.example', code: 'shop') }

      it 'reads the site of this seller' do
        result = call_tool(headers, 'get_site')

        expect(result['domain']).to eq('shop.example')
      end

      it 'saves a text on the site' do
        result = call_tool(headers, 'update_site', settings: { title: 'Моя лавка' })

        expect(result['settings']['title']).to eq('Моя лавка')
      end

      it 'saves a section and places a product on the site' do
        section = call_tool(headers, 'save_section', name: 'Кружки', slug: 'mugs')
        product = create(:product, name: 'Own mug', seller: seller, store: store)

        placement = call_tool(headers, 'place_product', id: product.prefixed_id,
                              own_site: true, section_ids: [section['id']])

        expect(section['slug']).to eq('mugs')
        expect(placement['own_site']).to be(true)
      end

      it 'refuses to place a product of another seller' do
        other_product = create(:product, name: 'Other mug', seller: other_seller, store: store)

        message = call_tool_error(headers, 'place_product', id: other_product.prefixed_id, own_site: true)

        expect(message).to be_present
      end
    end
  end
end
