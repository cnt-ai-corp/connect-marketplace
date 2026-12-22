require 'rails_helper'
require 'spree/api/testing_support/v3/base'

RSpec.describe 'Seller installments' do
  let!(:store) { create(:store, default: true) }
  let(:seller) { create(:seller, :approved, store: store, name: 'MOVLAEV') }
  let(:seller_user) { create(:admin_user, :without_admin_role).tap { |user| seller.add_user(user) } }
  let(:token) { Spree::Api::V3::TestingSupport.generate_jwt(seller_user, audience: Spree::Api::V3::JwtAuthentication::JWT_AUDIENCE_SELLER) }
  let(:headers) do
    { 'Authorization' => "Bearer #{token}", 'X-Spree-Seller-Id' => seller.prefixed_id, 'Content-Type' => 'application/json' }
  end
  let(:account_class) { ConnectMarket::Installments::Account }

  around do |example|
    previous = ConnectMarket::Installments::Client.adapter
    ConnectMarket::Installments::Client.adapter = FakeInstallmentsClient.new
    example.run
  ensure
    ConnectMarket::Installments::Client.adapter = previous
  end

  def approve!(attributes = {})
    account_class.create!({ seller: seller, status: 'approved', merchant_id: 'merchant-secret', enabled: false }.merge(attributes))
  end

  def provide_site(for_seller = seller, domain: 'movlaev.example.test')
    ConnectMarket::SellerSites::Provision.call(seller: for_seller, domain: domain, code: domain.split('.').first)
  end

  def key_headers(*scopes)
    key = ConnectMarket::SellerApiKey.create!(seller: seller, user: seller_user, name: 'CI', scopes: scopes)
    { 'Authorization' => "Bearer #{key.plaintext_token}", 'X-Spree-Seller-Id' => seller.prefixed_id, 'Content-Type' => 'application/json' }
  end

  def read_installments(request_headers = headers)
    get '/api/v3/seller/connect/installments', headers: request_headers
    JSON.parse(response.body)['data']
  end

  def write_installments(body, request_headers = headers)
    patch '/api/v3/seller/connect/installments', params: body.to_json, headers: request_headers
  end

  def get_site_via_mcp(request_headers)
    post '/api/v3/seller/mcp',
         params: { jsonrpc: '2.0', id: 1, method: 'tools/call', params: { name: 'get_site', arguments: {} } },
         headers: request_headers, as: :json
    JSON.parse(JSON.parse(response.body).dig('result', 'content', 0, 'text'))
  end

  describe 'GET /api/v3/seller/connect/installments' do
    it 'answers none without an agreement, and creates none' do
      data = nil

      expect { data = read_installments }.not_to change(account_class, :count)
      expect(data).to include('status' => 'none', 'enabled' => false, 'available' => false, 'connectable' => true, 'categories' => [])
    end

    it 'shows an approved agreement without its merchant id' do
      approve!

      data = read_installments

      expect(data).to include('status' => 'approved', 'enabled' => false, 'available' => false)
      expect(response.body).not_to include('merchant-secret')
    end

    it 'says the gateway is not connectable when none is set' do
      ConnectMarket::Installments::Client.adapter = nil
      approve!(enabled: true)

      expect(read_installments).to include('connectable' => false, 'available' => false)
    end

    it 'is available once the agreement is approved and enabled' do
      approve!(enabled: true)

      expect(read_installments).to include('available' => true)
    end

    it 'gives each section the code of its nearest category, inherited when it has none' do
      site = provide_site
      root = site.root_category
      ConnectMarket::Installments::CategoryCode.create!(category: root, code: 'books')
      create(:category, name: 'Inherits', parent: root)
      own = create(:category, name: 'Own', parent: root)
      ConnectMarket::Installments::CategoryCode.create!(category: own, code: 'electronics')

      categories = read_installments['categories']

      expect(categories).to contain_exactly(
        { 'name' => 'Inherits', 'code' => 'books', 'allowed' => true },
        { 'name' => 'Own', 'code' => 'electronics', 'allowed' => true }
      )
    end

    it 'marks a section with no code anywhere as not allowed' do
      site = provide_site
      create(:category, name: 'Toys', parent: site.root_category)

      expect(read_installments['categories']).to eq([{ 'name' => 'Toys', 'code' => nil, 'allowed' => false }])
    end

    it 'shows another seller nothing of this seller' do
      approve!(enabled: true)
      other = create(:seller, :approved, store: store, name: 'Other')
      other_user = create(:admin_user, :without_admin_role).tap { |user| other.add_user(user) }
      other_token = Spree::Api::V3::TestingSupport.generate_jwt(other_user, audience: Spree::Api::V3::JwtAuthentication::JWT_AUDIENCE_SELLER)

      data = read_installments({ 'Authorization' => "Bearer #{other_token}", 'X-Spree-Seller-Id' => other.prefixed_id })

      expect(data).to include('status' => 'none', 'enabled' => false)
    end

    it 'reads with a key that only has the read scope' do
      approve!

      get '/api/v3/seller/connect/installments', headers: key_headers('read_seller_profile')

      expect(response).to have_http_status(:ok)
    end
  end

  describe 'PATCH /api/v3/seller/connect/installments' do
    it 'refuses to switch on before approval' do
      account_class.create!(seller: seller, status: 'pending', enabled: false)

      write_installments({ enabled: true })

      expect(response).to have_http_status(:unprocessable_content)
      message = JSON.parse(response.body).dig('error', 'message')
      expect(message).to be_present
      expect(message).not_to include('translation missing')
      expect(account_class.find_by(seller: seller)).not_to be_enabled
    end

    it 'refuses to switch on without any agreement' do
      write_installments({ enabled: true })

      expect(response).to have_http_status(:unprocessable_content)
      expect(account_class.count).to eq(0)
    end

    it 'switches on an approved agreement' do
      approve!

      write_installments({ enabled: true })

      expect(response).to have_http_status(:ok)
      expect(JSON.parse(response.body)['data']).to include('enabled' => true, 'available' => true)
      expect(account_class.find_by(seller: seller)).to be_enabled
    end

    it 'switches off' do
      approve!(enabled: true)

      write_installments({ enabled: false })

      expect(response).to have_http_status(:ok)
      expect(account_class.find_by(seller: seller)).not_to be_enabled
    end

    it 'ignores status and merchant_id in the body' do
      approve!

      write_installments({ enabled: true, status: 'none', merchant_id: 'someone-else' })

      expect(response).to have_http_status(:ok)
      account = account_class.find_by(seller: seller)
      expect(account).to have_attributes(status: 'approved', merchant_id: 'merchant-secret', enabled: true)
    end

    it 'refuses a value that is not a boolean' do
      approve!

      write_installments({ enabled: 'true' })
      expect(response).to have_http_status(:unprocessable_content)

      write_installments({})
      expect(response).to have_http_status(:unprocessable_content)

      expect(account_class.find_by(seller: seller)).not_to be_enabled
    end

    it 'switches off without an agreement, and creates none' do
      write_installments({ enabled: false })

      expect(response).to have_http_status(:ok)
      expect(JSON.parse(response.body)['data']).to include('status' => 'none', 'enabled' => false)
      expect(account_class.count).to eq(0)
    end

    it 'refuses a key without write access' do
      approve!

      patch '/api/v3/seller/connect/installments', params: { enabled: true }.to_json,
                                                   headers: key_headers('read_seller_profile')

      expect(response).to have_http_status(:forbidden)
      expect(account_class.find_by(seller: seller)).not_to be_enabled
    end

    it 'does not let another seller switch on its own agreement through this seller' do
      other = create(:seller, :approved, store: store, name: 'Other')
      account_class.create!(seller: other, status: 'approved', merchant_id: 'other-merchant', enabled: false)

      write_installments({ enabled: true })

      expect(response).to have_http_status(:unprocessable_content)
      expect(account_class.find_by(seller: other)).not_to be_enabled
    end
  end

  describe 'MCP get_site' do
    it 'shows the installment status next to the site' do
      provide_site
      approve!(enabled: true)

      result = get_site_via_mcp(key_headers('read_seller_profile'))

      expect(result['domain']).to eq('movlaev.example.test')
      expect(result['installments']).to eq('status' => 'approved', 'enabled' => true)
    end
  end
end
