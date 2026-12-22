require 'rails_helper'

RSpec.describe 'Connect ID sign-in for customers' do
  let!(:store) { create(:store, default: true) }
  let(:api_key) { create(:api_key, :publishable, store: store) }
  let(:headers) { { 'x-spree-api-key' => api_key.token } }

  def sign_in(code: 'abc')
    post '/api/v3/store/auth/login',
         params: { provider: 'zitadel', code: code, code_verifier: 'verifier' }.to_json,
         headers: headers.merge('Content-Type' => 'application/json')
  end

  it 'creates the customer on first sign-in' do
    stub_connect_id(claims: { sub: 'cid-1', email: 'ada@cnt.test', email_verified: true,
                              given_name: 'Ada', family_name: 'Lovelace' })

    expect { sign_in }.to change(Spree.customer_class, :count).by(1)

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body).to include('token', 'refresh_token')
    customer = Spree.customer_class.find_by(email: 'ada@cnt.test')
    expect(customer).to have_attributes(first_name: 'Ada', last_name: 'Lovelace', password_digest: nil)
    expect(customer.identities.pluck(:provider, :uid)).to eq([%w[zitadel cid-1]])
  end

  it 'signs a returning customer in without creating another' do
    stub_connect_id(claims: { sub: 'cid-1', email: 'ada@cnt.test', email_verified: true })
    sign_in

    expect { sign_in }.not_to change(Spree.customer_class, :count)
    expect(response).to have_http_status(:ok)
  end

  # Connect ID does not require an email; every customer feature must still
  # work, so the account gets an address that receives no mail.
  it 'creates a customer who has no email in Connect ID' do
    stub_connect_id(claims: { sub: '395449937296359428' })

    expect { sign_in }.to change(Spree.customer_class, :count).by(1)

    expect(response).to have_http_status(:ok)
    expect(Spree.customer_class.last.email).to eq('395449937296359428@no-email.id.cnt.me')
  end

  it 'never uses an email Connect ID has not verified' do
    create(:customer, email: 'eve@cnt.test', password: 'secret123', password_confirmation: 'secret123')
    stub_connect_id(claims: { sub: 'cid-2', email: 'eve@cnt.test', email_verified: false })

    expect { sign_in }.to change(Spree.customer_class, :count).by(1)

    expect(response).to have_http_status(:ok)
    expect(Spree.customer_class.last.email).to eq('cid-2@no-email.id.cnt.me')
  end

  # A phone number is not an address anyone can receive mail at, so the
  # account gets the same synthetic address as one with no email.
  it 'gives a phone-only customer a synthetic address, not their phone number' do
    stub_connect_id(claims: { sub: 'cid-3', email: '79161234567@cnt.me', email_verified: true })

    sign_in

    expect(Spree.customer_class.last.email).to eq('cid-3@no-email.id.cnt.me')
  end

  it 'reopens the same account for the same Connect ID subject' do
    stub_connect_id(claims: { sub: 'cid-3', email: '79161234567@cnt.me', email_verified: true })
    sign_in

    expect { sign_in }.not_to change(Spree.customer_class, :count)
    expect(response).to have_http_status(:ok)
  end

  it 'does not open an account linked to another subject through the same phone address' do
    owner = create(:customer, email: '79161234567@cnt.me')
    owner.identities.create!(provider: 'zitadel', uid: 'cid-owner', info: {})
    stub_connect_id(claims: { sub: 'cid-new', email: '79161234567@cnt.me', email_verified: true })

    expect { sign_in }.to change(Spree.customer_class, :count).by(1)

    expect(response).to have_http_status(:ok)
    expect(owner.reload.identities.pluck(:uid)).to eq(['cid-owner'])
    expect(Spree.customer_class.find_by(email: 'cid-new@no-email.id.cnt.me').identities.pluck(:uid)).to eq(['cid-new'])
  end

  it 'marks Connect ID test accounts' do
    stub_connect_id(claims: { sub: 'cid-qa', email: 'qa@connect-id.test', email_verified: true })

    sign_in

    expect(Spree.customer_class.last.metadata).to eq('connect_id_test_account' => true)
  end

  # Whoever set a password on an address before its owner arrived through
  # Connect ID must lose every way back in.
  it 'takes over an existing account only by closing its password and sessions' do
    squatter = create(:customer, email: 'ada@cnt.test', password: 'secret123', password_confirmation: 'secret123')
    Spree::RefreshToken.create_for(squatter, audience: Spree::Api::V3::JwtAuthentication::JWT_AUDIENCE_STORE)
    stub_connect_id(claims: { sub: 'cid-1', email: 'ada@cnt.test', email_verified: true })

    sign_in

    expect(response).to have_http_status(:ok)
    expect(squatter.reload.password_digest).to be_nil
    expect(Spree::RefreshToken.where(user: squatter).pluck(:token)).to eq([response.parsed_body['refresh_token']])
  end

  it 'refuses a code Connect ID rejects' do
    stub_connect_id(claims: { sub: 'cid-1', email: 'ada@cnt.test', email_verified: true }, token_status: 400)

    sign_in

    expect(response).to have_http_status(:unauthorized)
  end
end
