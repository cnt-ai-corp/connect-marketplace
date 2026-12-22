require 'rails_helper'
require 'spree/api/testing_support/v3/base'

RSpec.describe 'Seller sites' do
  let!(:store) { create(:store, default: true) }
  let(:seller) { create(:seller, :approved, store: store, name: 'MOVLAEV') }
  let(:seller_user) { create(:admin_user, :without_admin_role).tap { |user| seller.add_user(user) } }
  let(:token) { Spree::Api::V3::TestingSupport.generate_jwt(seller_user, audience: Spree::Api::V3::JwtAuthentication::JWT_AUDIENCE_SELLER) }
  let(:headers) { { 'Authorization' => "Bearer #{token}", 'X-Spree-Seller-Id' => seller.prefixed_id } }
  let(:site) { ConnectMarket::SellerSites::Provision.call(seller: seller, domain: 'movlaev.example.test', code: 'movlaev') }

  def csk_headers(*scopes)
    key = ConnectMarket::SellerApiKey.create!(seller: seller, user: seller_user, name: 'CI', scopes: scopes)
    { 'Authorization' => "Bearer #{key.plaintext_token}" }
  end

  def other_seller_site
    other = create(:seller, :approved, store: store, name: 'Other')
    [other, ConnectMarket::SellerSites::Provision.call(seller: other, domain: 'other.example.test', code: 'other')]
  end

  describe 'GET and PATCH /api/v3/seller/connect/site' do
    it 'answers 404 without a site' do
      get '/api/v3/seller/connect/site', headers: headers

      expect(response).to have_http_status(:not_found)
    end

    it 'shows the site with its settings and sections' do
      site.update!(settings: { 'title' => 'MOVLAEV' })

      get '/api/v3/seller/connect/site', headers: headers

      data = JSON.parse(response.body)['data']
      expect(data).to include('id' => site.prefixed_id, 'domain' => 'movlaev.example.test', 'url' => 'https://movlaev.example.test',
                              'marketplace_auto_publish' => false, 'settings' => { 'title' => 'MOVLAEV' }, 'sections' => [])
    end

    it 'merges settings, and a null value removes its key' do
      site.update!(settings: { 'title' => 'MOVLAEV', 'telegram' => 'movlaev_shop' })

      patch '/api/v3/seller/connect/site', params: { settings: { title: nil, whatsapp: '79991234567' } }.to_json,
                                           headers: headers.merge('Content-Type' => 'application/json')

      expect(response).to have_http_status(:ok)
      expect(site.reload.settings).to eq('telegram' => 'movlaev_shop', 'whatsapp' => '79991234567')
    end

    it 'refuses an unknown key and a bad WhatsApp number' do
      site
      patch '/api/v3/seller/connect/site', params: { settings: { colour: 'red' } }.to_json,
                                           headers: headers.merge('Content-Type' => 'application/json')
      expect(response).to have_http_status(:unprocessable_content)

      patch '/api/v3/seller/connect/site', params: { settings: { whatsapp: '12' } }.to_json,
                                           headers: headers.merge('Content-Type' => 'application/json')
      expect(response).to have_http_status(:unprocessable_content)
    end

    it 'never changes marketplace_auto_publish' do
      site

      patch '/api/v3/seller/connect/site', params: { marketplace_auto_publish: true, settings: { title: 'Shop' } }.to_json,
                                           headers: headers.merge('Content-Type' => 'application/json')

      expect(response).to have_http_status(:ok)
      expect(site.reload.marketplace_auto_publish).to be(false)
    end
  end

  describe 'sections' do
    it 'creates, renames and deletes a section, and a deleted section keeps its products' do
      product = create(:product, store: store, seller: seller)
      site
      post '/api/v3/seller/connect/site/sections', params: { name: 'Bags', slug: 'bags', description: 'Leather' }.to_json,
                                                   headers: headers.merge('Content-Type' => 'application/json')
      expect(response).to have_http_status(:created)
      section_id = JSON.parse(response.body).dig('data', 'id')
      expect(JSON.parse(response.body).dig('data', 'url')).to eq('https://movlaev.example.test/catalog/bags')

      patch "/api/v3/seller/connect/site/sections/#{section_id}", params: { name: 'Totes' }.to_json,
                                                                  headers: headers.merge('Content-Type' => 'application/json')
      expect(response).to have_http_status(:ok)
      expect(JSON.parse(response.body).dig('data', 'slug')).to eq('bags')

      section = Spree::Category.find_by_prefix_id!(section_id)
      section.products << product

      delete "/api/v3/seller/connect/site/sections/#{section_id}", headers: headers
      expect(response).to have_http_status(:no_content)
      expect(Spree::Category.exists?(section.id)).to be(false)
      expect(product.reload.categories).to be_empty
      expect(Spree::Product.exists?(product.id)).to be(true)
    end

    it 'answers 404 for another seller\'s section and product' do
      other, other_site = other_seller_site
      site
      other_section = ConnectMarket::SellerSites::SaveSection.call(site: other_site, name: 'X', slug: 'x')
      other_product = create(:product, store: store, seller: other)

      patch "/api/v3/seller/connect/site/sections/#{other_section.prefixed_id}", params: { name: 'Y' }.to_json,
                                                                                headers: headers.merge('Content-Type' => 'application/json')
      expect(response).to have_http_status(:not_found)

      put "/api/v3/seller/connect/products/#{other_product.prefixed_id}/placement", params: { marketplace: false }.to_json,
                                                                                    headers: headers.merge('Content-Type' => 'application/json')
      expect(response).to have_http_status(:not_found)
    end
  end

  describe 'PUT /api/v3/seller/connect/products/:id/placement' do
    let(:product) do
      create(:product, store: store, seller: seller)
        .tap { |record| record.product_publications.destroy_all; record.product_publications.reset }
    end

    it 'refuses marketplace: true for a product that is not on the marketplace, with 422 marketplace_needs_staff' do
      site

      put "/api/v3/seller/connect/products/#{product.prefixed_id}/placement", params: { marketplace: true }.to_json,
                                                                             headers: headers.merge('Content-Type' => 'application/json')

      expect(response).to have_http_status(:unprocessable_content)
      expect(JSON.parse(response.body).dig('error', 'code')).to eq('marketplace_needs_staff')
    end

    it 'lists the product on the marketplace when the site may list on it' do
      site.update!(marketplace_auto_publish: true)

      put "/api/v3/seller/connect/products/#{product.prefixed_id}/placement", params: { marketplace: true }.to_json,
                                                                             headers: headers.merge('Content-Type' => 'application/json')

      expect(response).to have_http_status(:ok)
      expect(JSON.parse(response.body)['data']).to include('marketplace' => true)
      expect(product.reload.product_publications.pluck(:channel_id)).to include(store.default_channel.id)
    end

    it 'places the product on the site and in its sections, and replaces only this site\'s sections' do
      site
      section = ConnectMarket::SellerSites::SaveSection.call(site: site, name: 'Bags', slug: 'bags')

      put "/api/v3/seller/connect/products/#{product.prefixed_id}/placement",
          params: { own_site: true, section_ids: [section.prefixed_id] }.to_json,
          headers: headers.merge('Content-Type' => 'application/json')

      expect(response).to have_http_status(:ok)
      data = JSON.parse(response.body)['data']
      expect(data).to include('own_site' => true, 'section_ids' => [section.prefixed_id], 'url' => 'https://movlaev.example.test/product/' + product.slug)
      expect(product.reload.product_publications.pluck(:channel_id)).to eq([site.channel_id])

      put "/api/v3/seller/connect/products/#{product.prefixed_id}/placement", params: { section_ids: [] }.to_json,
                                                                             headers: headers.merge('Content-Type' => 'application/json')
      expect(JSON.parse(response.body)['data']).to include('section_ids' => [])
      expect(product.reload.categories).to be_empty
    end

    it 'answers 404 for a section id from another site' do
      site
      _other, other_site = other_seller_site
      other_section = ConnectMarket::SellerSites::SaveSection.call(site: other_site, name: 'X', slug: 'x')

      put "/api/v3/seller/connect/products/#{product.prefixed_id}/placement",
          params: { section_ids: [other_section.prefixed_id] }.to_json,
          headers: headers.merge('Content-Type' => 'application/json')

      expect(response).to have_http_status(:not_found)
    end

    it 'refuses a key with only read_products, with 403' do
      put "/api/v3/seller/connect/products/#{product.prefixed_id}/placement", params: { marketplace: false }.to_json,
                                                                             headers: csk_headers('read_products').merge('Content-Type' => 'application/json')

      expect(response).to have_http_status(:forbidden)
    end
  end

  describe 'GET /api/v3/store/connect/site' do
    it 'answers with the site to a key bound to its channel' do
      site.update!(settings: { 'title' => 'MOVLAEV' })
      key = create(:api_key, :publishable, store: store, channel: site.channel)

      get '/api/v3/store/connect/site', headers: { 'x-spree-api-key' => key.token }

      expect(response).to have_http_status(:ok)
      expect(JSON.parse(response.body)['data']).to include(
        'domain' => 'movlaev.example.test', 'url' => 'https://movlaev.example.test',
        'seller' => { 'id' => seller.prefixed_id, 'name' => 'MOVLAEV' },
        'root_category_id' => site.root_category.prefixed_id, 'settings' => { 'title' => 'MOVLAEV' }
      )
    end

    it 'answers 404 to a key without a site channel' do
      site
      key = create(:api_key, :publishable, store: store)

      get '/api/v3/store/connect/site', headers: { 'x-spree-api-key' => key.token }

      expect(response).to have_http_status(:not_found)
    end
  end

  describe 'Store API products with a site key' do
    it 'shows only the products of that site' do
      site
      on_site = create(:product, store: store, seller: seller, status: 'active')
                  .tap { |record| record.product_publications.destroy_all; record.product_publications.reset }
      site.channel.add_products([on_site.id])
      elsewhere = create(:product, store: store, seller: seller, status: 'active')
                  .tap { |record| record.product_publications.destroy_all; record.product_publications.reset }
      store.default_channel.add_products([elsewhere.id])
      key = create(:api_key, :publishable, store: store, channel: site.channel)

      get '/api/v3/store/products', headers: { 'x-spree-api-key' => key.token }

      ids = JSON.parse(response.body)['data'].map { |item| item['id'] }
      expect(ids).to include(on_site.prefixed_id)
      expect(ids).not_to include(elsewhere.prefixed_id)
    end
  end
end
