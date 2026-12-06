require 'rails_helper'

# CI boots the app with CONNECT_ID_PASSWORD_LOGIN=false, the production mode.
RSpec.describe 'Password sign-in is closed when Connect ID is the only way in' do
  let!(:store) { create(:store, default: true) }
  let(:api_key) { create(:api_key, :publishable, store: store) }
  let(:json) { { 'x-spree-api-key' => api_key.token, 'Content-Type' => 'application/json' } }

  it 'refuses customer registration' do
    expect do
      post '/api/v3/store/customers',
           params: { email: 'eve@cnt.test', password: 'secret123', password_confirmation: 'secret123' }.to_json,
           headers: json
    end.not_to change(Spree.customer_class, :count)

    expect(response).to have_http_status(:not_found)
  end

  it 'refuses password resets on every surface' do
    %w[/api/v3/store/password_resets /api/v3/admin/auth/password_resets /api/v3/seller/auth/password_resets].each do |path|
      post path, params: { email: 'eve@cnt.test' }.to_json, headers: json

      expect(response).to have_http_status(:not_found), path
    end
  end

  it 'refuses email and password sign-in on every surface' do
    %w[/api/v3/store/auth/login /api/v3/admin/auth/login /api/v3/seller/auth/login].each do |path|
      post path, params: { email: 'eve@cnt.test', password: 'secret123' }.to_json, headers: json

      expect(response).to have_http_status(:bad_request), path
    end
  end
end
