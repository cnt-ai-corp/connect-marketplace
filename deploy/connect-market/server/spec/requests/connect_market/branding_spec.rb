require 'rails_helper'

RSpec.describe 'Connect Market branding' do
  let!(:store) { create(:store, default: true) }

  describe 'MCP endpoint' do
    it 'refuses an unauthenticated call with a Connect Market message' do
      post '/api/v3/admin/mcp',
           params: { jsonrpc: '2.0', id: 1, method: 'tools/list' }.to_json,
           headers: { 'Content-Type' => 'application/json' }

      expect(response).to have_http_status(:unauthorized)
      message = JSON.parse(response.body).dig('error', 'message')
      expect(message).not_to include('Spree')
      expect(message).to include('Connect Market')
    end

    it 'names the server Connect Market' do
      context = Spree::AgentTools::Context.new(store: store, user: create(:admin_user), granted_scopes: [])

      expect(Spree::Mcp::Server.for(context).name).to eq('connect-market-admin')
    end
  end

  describe 'API discovery' do
    it 'keeps Connect Market text and the X-Spree-Api-Key contract name' do
      get '/api/v3/admin'

      expect(response).to have_http_status(:ok)
      expect(response.body).not_to include('spreecommerce')
      expect(response.body).to include('X-Spree-Api-Key')
    end

    it 'contains no Spree Commerce or spreecommerce text on the index' do
      get '/api/v3'

      expect(response).to have_http_status(:ok)
      expect(response.body).not_to include('spreecommerce')
      expect(response.body).not_to include('Spree Commerce')
    end
  end

  it 'rewrites protected-resource metadata without spreecommerce' do
    get '/api/v3/oauth/protected-resource/admin'

    expect(response).to have_http_status(:ok)
    expect(response.body).not_to include('spreecommerce')
  end

  describe 'ConnectMarket::Branding.rebrand' do
    it 'rewrites brand words' do
      expect(ConnectMarket::Branding.rebrand('Spree Commerce and Spree admin'))
        .to eq('Connect Market and Connect Market admin')
    end

    it 'leaves identifiers alone' do
      expect(ConnectMarket::Branding.rebrand('Send X-Spree-Api-Key, see Spree::Product, @spree/sdk, this Spree store'))
        .to eq('Send X-Spree-Api-Key, see Spree::Product, @spree/sdk, this Connect Market store')
    end
  end

  describe 'connect_market:brand rake task' do
    before do
      Rails.application.load_tasks unless Rake::Task.task_defined?('connect_market:brand')
      Rake::Task['connect_market:brand'].reenable
    end

    it 'names the default store Connect Market' do
      expect { Rake::Task['connect_market:brand'].invoke }.to output(/Branded store/).to_stdout

      expect(store.reload.name).to eq('Connect Market')
    end
  end

  it 'serves a 404 page that says Connect Market' do
    page = File.read(Rails.root.join('public/404.html'))

    expect(page).to include('Connect Market')
    expect(page).not_to include('Spree')
  end
end
