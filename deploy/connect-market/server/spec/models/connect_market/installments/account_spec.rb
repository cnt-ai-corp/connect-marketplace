require 'rails_helper'

RSpec.describe ConnectMarket::Installments::Account do
  let!(:store) { create(:store, default: true) }
  let(:seller) { create(:seller, :approved, store:) }

  def build_account(**attributes)
    described_class.new(seller:, status: 'approved', enabled: true, merchant_id: 'merchant-1', **attributes)
  end

  it 'rejects an unknown status' do
    expect(build_account(status: 'active')).not_to be_valid
  end

  it 'stores a blank merchant id as nil' do
    account = build_account(merchant_id: '  ')
    account.save!
    expect(account.reload.merchant_id).to be_nil
  end

  it 'rejects a merchant id that another seller already uses' do
    build_account.save!
    other = create(:seller, :approved, store:)
    expect(build_account(seller: other, merchant_id: 'merchant-1')).not_to be_valid
  end

  describe '#usable?' do
    it 'is true for an approved, enabled account with a merchant id' do
      expect(build_account).to be_usable
    end

    it 'is false when the status is not approved' do
      expect(build_account(status: 'pending')).not_to be_usable
    end

    it 'is false when the account is disabled' do
      expect(build_account(enabled: false)).not_to be_usable
    end

    it 'is false without a merchant id' do
      expect(build_account(merchant_id: nil)).not_to be_usable
    end
  end
end
