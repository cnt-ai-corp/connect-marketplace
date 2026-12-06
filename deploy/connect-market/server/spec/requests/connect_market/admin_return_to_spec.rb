require 'rails_helper'

RSpec.describe 'Admin consent survives Connect ID sign-in' do
  let!(:store) { create(:store, default: true) }
  let(:application) do
    store.oauth_applications.create!(
      name: 'Claude', redirect_uri: 'https://example.test/cb', confidential: false
    )
  end
  let(:challenge) { Base64.urlsafe_encode64(Digest::SHA256.digest('v' * 64), padding: false) }

  describe 'authorize endpoint' do
    it 'remembers the consent URL in a signed cookie and redirects to consent' do
      get '/oauth/authorize', params: {
        client_id: application.uid, redirect_uri: application.redirect_uri,
        response_type: 'code', code_challenge: challenge, code_challenge_method: 'S256'
      }

      expect(response).to have_http_status(:found)
      expect(response.location).to include('/oauth/authorize')
      expect(response.cookies['cm_admin_return_to']).to be_present
    end
  end

  describe 'authorize endpoint for another audience' do
    it 'does not remember a buyer or seller consent' do
      get '/oauth/authorize', params: {
        client_id: application.uid, redirect_uri: application.redirect_uri,
        response_type: 'code', code_challenge: challenge, code_challenge_method: 'S256',
        resource: 'https://market.test/api/v3/store/mcp'
      }

      expect(response.cookies['cm_admin_return_to']).to be_nil
    end
  end

  describe 'Connect ID callback' do
    let(:admin) { create(:admin_user) }
    let(:result) { double(success?: success, value: admin) }
    let(:strategy) { double(callback: result) }
    let(:authorize_params) do
      {
        client_id: application.uid, redirect_uri: application.redirect_uri,
        response_type: 'code', code_challenge: challenge, code_challenge_method: 'S256'
      }
    end

    before do
      allow_any_instance_of(Spree::Api::V3::Admin::AuthController).to receive(:valid_oauth_state?).and_return(true)
      allow(Spree.admin_authentication_strategies).to receive(:build).and_return(strategy)
      get '/oauth/authorize', params: authorize_params
      @consent_url = response.location
    end

    context 'when sign-in succeeds' do
      let(:success) { true }

      it 'returns to the consent screen and forgets the URL' do
        get '/api/v3/admin/auth/callback/connect_id', params: { code: 'c', state: 's' }

        expect(response).to have_http_status(:found)
        expect(response.location).to eq(@consent_url)
        expect(cookies['cm_admin_return_to']).to be_blank
      end
    end

    context 'when sign-in fails' do
      let(:success) { false }

      it 'goes to the login error and forgets the URL' do
        get '/api/v3/admin/auth/callback/connect_id', params: { code: 'c', state: 's' }

        expect(response.location).to include('/login?error=')
        expect(cookies['cm_admin_return_to']).to be_blank
      end
    end
  end

  describe 'return URL check' do
    let(:controller_instance) { Spree::Api::V3::Admin::AuthController.new }

    before do
      allow(controller_instance).to receive(:dashboard_url).and_return('https://market.test/dashboard')
    end

    it 'accepts only consent URLs on our dashboard' do
      accepted = ['https://market.test/dashboard/store_x/oauth/authorize?a=1', '/dashboard/store_x/oauth/authorize?a=1']
      rejected = [
        'https://evil.test/dashboard/x/oauth/authorize',
        'https://market.test/other',
        'javascript:alert(1)',
        nil,
        'https://market.test/dashboard/store_x/orders'
      ]

      accepted.each { |url| expect(controller_instance.send(:safe_return_to?, url)).to be(true), url }
      rejected.each { |url| expect(controller_instance.send(:safe_return_to?, url)).to be(false), url.inspect }
    end
  end
end
