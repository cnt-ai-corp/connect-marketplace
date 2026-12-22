require 'rails_helper'

RSpec.describe ConnectMarket::SellerSite, 'temporary domain' do
  let!(:store) { create(:store, default: true) }
  let(:seller) { create(:seller, :approved, store: store, name: 'MOVLAEV') }
  let(:site) { ConnectMarket::SellerSites::Provision.call(seller: seller, domain: 'movlaev.example.test', code: 'movlaev') }

  it 'keeps url and urls on the main domain without a temporary address' do
    expect(site.url).to eq('https://movlaev.example.test')
    expect(site.urls).to eq(['https://movlaev.example.test'])
  end

  it 'serves the temporary address first, then the main domain' do
    site.update!(temporary_domain: 'movlaev.tmp.example.test')

    expect(site.url).to eq('https://movlaev.tmp.example.test')
    expect(site.urls).to eq(['https://movlaev.tmp.example.test', 'https://movlaev.example.test'])
  end

  it 'refuses a temporary address in the wrong format' do
    ['https://a.b', 'a b.ru', 'a'].each do |value|
      site.temporary_domain = value

      expect(site).not_to be_valid, value
      expect(site.errors[:temporary_domain]).to be_present
    end
  end

  it 'saves an empty temporary address as nil' do
    site.update!(temporary_domain: '')

    expect(site.reload.temporary_domain).to be_nil
  end

  it 'refuses a temporary address another site already uses' do
    site.update!(temporary_domain: 'movlaev.tmp.example.test')
    other = ConnectMarket::SellerSites::Provision.call(
      seller: create(:seller, :approved, store: store, name: 'Other'), domain: 'other.example.test', code: 'other'
    )

    other.temporary_domain = 'movlaev.tmp.example.test'

    expect(other).not_to be_valid
    expect(other.errors[:temporary_domain]).to be_present
  end
end
