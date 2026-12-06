require 'rails_helper'

RSpec.describe 'Connect ID sign-in for sellers' do
  let!(:store) { create(:store, default: true) }
  let(:seller) { create(:seller, :approved, store: store) }
  let(:seller_role) { create(:role, name: 'Seller', resource: seller, permissions: %w[write_products]) }
  let(:seller_user) do
    create(:admin_user, :without_admin_role, email: 'seller@cnt.test').tap { |user| seller.add_user(user, seller_role) }
  end

  def start_sign_in
    get '/api/v3/seller/auth/connect_id/start'
    Rack::Utils.parse_query(URI(response.location).query)
  end

  def seller_refresh_tokens
    Spree::RefreshToken.for_audience(Spree::Api::V3::JwtAuthentication::JWT_AUDIENCE_SELLER)
  end

  before { stub_connect_id(claims: { sub: 'cid-seller-1', email: seller_user.email, email_verified: true }) }

  it 'sends the browser to Connect ID with PKCE and the seller callback' do
    query = start_sign_in

    expect(response).to have_http_status(:found)
    expect(response.location).to start_with("#{ConnectIdStub::ISSUER}/oauth/v2/authorize?")
    expect(query).to include(
      'client_id' => ENV.fetch('CONNECT_ID_CLIENT_ID'),
      'redirect_uri' => "https://#{ENV.fetch('SPREE_HOST')}/api/v3/seller/auth/connect_id/callback",
      'code_challenge_method' => 'S256'
    )
    expect(query['code_challenge']).to be_present
    expect(query['state']).to be_present
  end

  it 'signs a seller in and links their Connect ID' do
    state = start_sign_in['state']

    expect { get '/api/v3/seller/auth/connect_id/callback', params: { code: 'abc', state: state } }.
      to change { seller_refresh_tokens.where(user: seller_user).count }.by(1)

    expect(response).to have_http_status(:found)
    expect(response.location).not_to include('error=')
    expect(Spree::UserIdentity.find_by(provider: 'zitadel', uid: 'cid-seller-1').user).to eq(seller_user)
    expect(WebMock).to have_requested(:post, "#{ConnectIdStub::ISSUER}/oauth/v2/token").
      with { |request| Rack::Utils.parse_query(request.body)['code_verifier'].present? }
  end

  it 'refuses a forged state' do
    start_sign_in

    get '/api/v3/seller/auth/connect_id/callback', params: { code: 'abc', state: 'forged' }

    expect(response.location).to end_with('/login?error=invalid_oauth_state')
    expect(WebMock).not_to have_requested(:post, "#{ConnectIdStub::ISSUER}/oauth/v2/token")
  end

  it 'refuses staff who run no seller' do
    staff = create(:admin_user, email: 'staff@cnt.test')
    stub_connect_id(claims: { sub: 'cid-staff', email: staff.email, email_verified: true })
    state = start_sign_in['state']

    get '/api/v3/seller/auth/connect_id/callback', params: { code: 'abc', state: state }

    expect(response.location).to end_with('/login?error=account_not_provisioned')
    expect(seller_refresh_tokens.count).to eq(0)
  end

  it 'never creates an account for an unknown Connect ID user' do
    stub_connect_id(claims: { sub: 'cid-new', email: 'nobody@cnt.test', email_verified: true })
    state = start_sign_in['state']

    expect { get '/api/v3/seller/auth/connect_id/callback', params: { code: 'abc', state: state } }.
      not_to change(Spree.admin_user_class, :count)

    expect(response.location).to end_with('/login?error=account_not_provisioned')
  end

  it 'lists Connect ID, and no password, as the way into the seller panel' do
    get '/api/v3/seller/auth/providers'

    expect(response.parsed_body['providers']).to eq(
      [{ 'key' => 'zitadel', 'kind' => 'redirect', 'label' => 'Connect ID',
         'authorization_url' => "https://#{ENV.fetch('SPREE_HOST')}/api/v3/seller/auth/connect_id/start" }]
    )
  end
end
