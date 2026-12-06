require 'rails_helper'

RSpec.describe ConnectMarket::SellerApiKey, type: :model do
  let!(:store) { create(:store, default: true) }
  let(:seller) { create(:seller, :approved, store: store) }
  let(:seller_role) { create(:role, name: 'Seller', resource: seller, permissions: %w[write_products read_orders]) }
  let(:seller_user) do
    create(:admin_user, :without_admin_role).tap { |user| seller.add_user(user, seller_role) }
  end
  let(:scopes) { %w[write_products read_orders] }

  def create_key(**attrs)
    described_class.create!({ seller: seller, user: seller_user, name: 'CI', scopes: scopes }.merge(attrs))
  end

  describe 'creating a key' do
    it 'returns the plaintext token once and stores only its prefix and digest' do
      key = create_key

      expect(key.plaintext_token).to start_with('csk_')
      expect(key.token_prefix).to eq(key.plaintext_token[0, 12])
      expect(key.token_digest).not_to eq(key.plaintext_token)
      expect(key.token_digest).not_to include(key.plaintext_token)

      key.reload
      expect(key.plaintext_token).to be_nil
    end
  end

  describe '.authenticate' do
    it 'returns the key for its plaintext token' do
      key = create_key

      expect(described_class.authenticate(key.plaintext_token)).to eq(key)
    end

    it 'returns nil for wrong, missing, foreign or oversized tokens' do
      create_key

      expect(described_class.authenticate('csk_wrong')).to be_nil
      expect(described_class.authenticate(nil)).to be_nil
      expect(described_class.authenticate('sk_x')).to be_nil
      expect(described_class.authenticate('csk_' + ('a' * 196))).to be_nil
    end

    it 'does not return a revoked key' do
      key = create_key
      key.revoke!(by: seller_user)

      expect(described_class.authenticate(key.plaintext_token)).to be_nil
      key.reload
      expect(key.revoked_at).to be_present
      expect(key.revoked_by).to eq(seller_user)
    end

    it 'keeps the first revocation time when revoked again' do
      key = create_key
      key.revoke!(by: seller_user)
      first_revoked_at = key.reload.revoked_at

      key.revoke!(by: seller_user)

      expect(key.reload.revoked_at).to eq(first_revoked_at)
    end

    it 'does not return an expired key' do
      key = create_key
      key.update_column(:expires_at, 1.minute.ago)

      expect(described_class.authenticate(key.plaintext_token)).to be_nil
    end

    it 'does not return a key once the user loses the seller role' do
      key = create_key
      Spree::RoleUser.where(user: seller_user).destroy_all

      expect(described_class.authenticate(key.plaintext_token)).to be_nil
    end

    it 'does not return a key for a deactivated user' do
      if Spree::AdminUser.column_names.include?('deactivated_at')
        key = create_key
        seller_user.update_column(:deactivated_at, Time.current)

        expect(described_class.authenticate(key.plaintext_token)).to be_nil
      end
    end
  end

  describe 'validations' do
    it 'rejects an unknown scope' do
      key = described_class.new(seller: seller, user: seller_user, name: 'CI', scopes: %w[write_everything])

      expect(key).not_to be_valid
      expect(key.errors[:scopes].join).to include('write_everything')
    end

    it 'rejects a staff-only scope' do
      key = described_class.new(seller: seller, user: seller_user, name: 'CI', scopes: %w[write_settings])

      expect(key).not_to be_valid
      expect(key.errors[:scopes]).to be_present
    end

    it 'rejects an empty list of scopes' do
      key = described_class.new(seller: seller, user: seller_user, name: 'CI', scopes: [])

      expect(key).not_to be_valid
      expect(key.errors[:scopes]).to be_present
    end

    it 'rejects changing scopes after creation' do
      key = create_key
      key.scopes = %w[write_products]

      expect(key).not_to be_valid
      expect(key.errors[:scopes]).to be_present
    end

    it 'rejects a user who is not a member of the seller' do
      outsider = create(:admin_user, :without_admin_role)
      key = described_class.new(seller: seller, user: outsider, name: 'CI', scopes: scopes)

      expect(key).not_to be_valid
      expect(key.errors[:user]).to include('is not a member of this seller')
    end
  end

  describe '#touch_last_used!' do
    it 'sets last_used_at and does not change it again within the hour' do
      key = create_key

      key.touch_last_used!
      first_used_at = key.reload.last_used_at
      expect(first_used_at).to be_present

      key.touch_last_used!
      expect(key.reload.last_used_at).to eq(first_used_at)
    end
  end

  describe 'public IDs' do
    it 'uses the skey prefix and does not expose the integer id' do
      key = create_key

      expect(key.prefixed_id).to start_with('skey_')
      expect(key.prefixed_id).not_to eq("skey_#{key.id}")
      expect(described_class.find_by_prefix_id(key.prefixed_id)).to eq(key)
      expect(described_class.find_by_prefix_id('csk_whatever')).to be_nil
    end
  end
end
