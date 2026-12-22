require 'rails_helper'

RSpec.describe ConnectMarket::SellerSite do
  let!(:store) { create(:store, default: true) }
  let(:seller) { create(:seller, :approved, store: store, name: 'MOVLAEV') }

  def provision(code: 'movlaev', domain: 'movlaev.example.test')
    ConnectMarket::SellerSites::Provision.call(seller: seller, domain: domain, code: code)
  end

  describe 'Provision' do
    it 'creates the channel, the root category and the site, and publishes the root on the channel only' do
      site = provision

      expect(site.channel.code).to eq('movlaev')
      expect(site.channel.store).to eq(store)
      expect(site.root_category.permalink).to eq('movlaev')
      expect(site.channel.category_publications.where(category: site.root_category)).to exist
      expect(store.default_channel.category_publications.where(category: site.root_category)).not_to exist
    end

    it 'returns the same site when it runs again' do
      site = provision

      expect(provision).to eq(site)
      expect(ConnectMarket::SellerSite.count).to eq(1)
    end
  end

  describe 'settings' do
    let(:site) { provision }

    it 'accepts the known keys' do
      site.settings = { 'title' => 'MOVLAEV', 'whatsapp' => '79991234567', 'telegram' => '+79991234567' }

      expect(site).to be_valid
    end

    it 'refuses an unknown key' do
      site.settings = { 'colour' => 'red' }

      expect(site).not_to be_valid
      expect(site.errors[:settings].join).to include('colour')
    end

    it 'refuses a text longer than 500 characters' do
      site.settings = { 'title' => 'a' * 501 }

      expect(site).not_to be_valid
    end

    it 'refuses a WhatsApp number that is not 10 to 15 digits' do
      site.settings = { 'whatsapp' => '+7999' }

      expect(site).not_to be_valid
    end

    it 'accepts a Telegram username and refuses a short one' do
      site.settings = { 'telegram' => 'movlaev_shop' }
      expect(site).to be_valid

      site.settings = { 'telegram' => 'abc' }
      expect(site).not_to be_valid
    end
  end

  describe 'SaveSection' do
    let(:site) { provision }

    it 'creates a child of the root, published on the site channel only' do
      section = ConnectMarket::SellerSites::SaveSection.call(site: site, name: 'Bags', slug: 'bags', description: 'Leather bags')

      expect(section.permalink).to eq('movlaev/bags')
      expect(site.sections).to eq([section])
      expect(site.channel.category_publications.where(category: section)).to exist
      expect(store.default_channel.category_publications.where(category: section)).not_to exist
      expect(site.section_payload(section)).to include(slug: 'bags', url: 'https://movlaev.example.test/catalog/bags')
    end

    it 'renames a section and keeps the fields that are not sent' do
      section = ConnectMarket::SellerSites::SaveSection.call(site: site, name: 'Bags', slug: 'bags', meta_title: 'Old title')

      renamed = ConnectMarket::SellerSites::SaveSection.call(site: site, section: section, name: 'Totes', slug: 'totes')

      expect(renamed.permalink).to eq('movlaev/totes')
      expect(renamed.meta_title).to eq('Old title')
    end

    it 'refuses a slug with capitals or spaces' do
      expect do
        ConnectMarket::SellerSites::SaveSection.call(site: site, name: 'Bags', slug: 'Bad Slug')
      end.to raise_error(ActiveRecord::RecordInvalid)
    end
  end

  describe 'product approval through the proposal workflow' do
    let!(:site) { provision }
    let(:product) do
      create(:product, store: store, seller: seller, status: 'draft')
        .tap { |record| record.product_publications.destroy_all; record.product_publications.reset }
    end

    it 'activates a product on the site without a review and keeps it off the marketplace' do
      result = Spree.product_propose_workflow.call(product: product)

      expect(result).to be_success
      expect(product.reload).to be_active
      expect(product.product_publications.pluck(:channel_id)).to eq([site.channel_id])
    end

    it 'keeps a seller without a site waiting for review' do
      other = create(:seller, :approved, store: store)
      product = create(:product, store: store, seller: other, status: 'draft')
                  .tap { |record| record.product_publications.destroy_all; record.product_publications.reset }

      Spree.product_propose_workflow.call(product: product)

      expect(product.reload).to be_proposed
    end

    it 'keeps a product that is already on the marketplace waiting for review' do
      store.default_channel.add_products([product.id])

      Spree.product_propose_workflow.call(product: product)

      expect(product.reload).to be_proposed
    end

    it 'keeps a product whose last review was a rejection waiting for review' do
      product.submissions.create!(status: 'rejected')
      product.update!(status: 'rejected')

      Spree.product_propose_workflow.call(product: product)

      expect(product.reload).to be_proposed
    end
  end

  describe '.for_channel and .for_seller' do
    it 'finds only active sites' do
      site = provision
      expect(described_class.for_seller(seller)).to eq(site)
      expect(described_class.for_channel(site.channel)).to eq(site)

      site.update!(active: false)
      expect(described_class.for_seller(seller)).to be_nil
      expect(described_class.for_channel(site.channel)).to be_nil
    end
  end
end
