require 'rails_helper'

RSpec.describe ConnectId::PhoneAddressLinking do
  let!(:store) { create(:store, default: true) }
  let(:phone_address) { '79161234567@cnt.me' }
  let(:connect_options) do
    { issuer: 'https://login.cnt.test', client_id: 'client-test', client_secret: 'secret-test',
      redirect_uri: 'https://market.test/callback', label: 'Connect ID' }
  end

  def claims(sub, email)
    { 'sub' => sub, 'email' => email, 'email_verified' => true }
  end

  def strategy_for(factory, user_class)
    factory.build(params: { provider: 'zitadel' }, request_env: {}, user_class: user_class)
  end

  def customer_strategy
    strategy_for(
      ConnectId::CodeExchangeStrategy.configure(**connect_options, start_url: 'https://market.test/start', provision: true),
      Spree.customer_class
    )
  end

  def seller_strategy
    strategy_for(
      ConnectId::CodeExchangeStrategy.configure(**connect_options, start_url: 'https://market.test/start'),
      Spree.admin_user_class
    )
  end

  def staff_strategy
    strategy_for(ConnectId::StaffStrategy.configure(**connect_options), Spree.admin_user_class)
  end

  def resolve(strategy, claims)
    strategy.send(:resolve_user, claims)
  end

  def linked_account(user_class, email, sub)
    user_class.create!(email: email).tap do |user|
      user.identities.create!(provider: 'zitadel', uid: sub, info: {})
    end
  end

  describe 'a phone address already linked to another subject' do
    it 'does not open a customer account: a new one is provisioned instead' do
      owner = linked_account(Spree.customer_class, phone_address, 'cid-a')

      result = resolve(customer_strategy, claims('cid-b', phone_address))

      expect(result).to be_success
      expect(result.value).not_to eq(owner)
      expect(result.value.email).to eq('cid-b@no-email.id.cnt.me')
    end

    it 'refuses a seller sign-in' do
      linked_account(Spree.admin_user_class, phone_address, 'cid-a')

      expect(resolve(seller_strategy, claims('cid-b', phone_address))).not_to be_success
    end

    it 'refuses a staff sign-in' do
      linked_account(Spree.admin_user_class, phone_address, 'cid-a')

      expect(resolve(staff_strategy, claims('cid-b', phone_address))).not_to be_success
    end

    it 'still opens the account for its own subject' do
      owner = linked_account(Spree.admin_user_class, phone_address, 'cid-a')

      expect(resolve(staff_strategy, claims('cid-a', phone_address)).value).to eq(owner)
    end
  end

  it 'links an invited staff member with a phone address on first sign-in' do
    invited = create(:admin_user, :without_admin_role, email: phone_address)

    result = resolve(staff_strategy, claims('cid-new', phone_address))

    expect(result.value).to eq(invited)
    expect(invited.identities.pluck(:uid)).to eq(['cid-new'])
  end

  it 'links a verified ordinary email as before' do
    invited = create(:admin_user, :without_admin_role, email: 'ada@cnt.test')

    result = resolve(staff_strategy, claims('cid-ada', 'ada@cnt.test'))

    expect(result.value).to eq(invited)
    expect(invited.identities.pluck(:uid)).to eq(['cid-ada'])
  end
end
