require 'rails_helper'

RSpec.describe ConnectMarket::Installments::CategoryCode do
  let!(:store) { create(:store, default: true) }
  let(:root) { create(:category, name: 'Root') }
  let(:branch) { create(:category, name: 'Branch', parent: root) }
  let(:leaf) { create(:category, name: 'Leaf', parent: branch) }

  def product_in(*categories)
    create(:product, store:, categories:)
  end

  it 'accepts a code from the list' do
    expect(described_class.new(category: root, code: 'electronics')).to be_valid
  end

  it 'refuses an unknown code and saves nothing' do
    record = described_class.new(category: root, code: 'toys')
    expect(record).not_to be_valid
    expect { record.save }.not_to change(described_class, :count)
  end

  describe '.for_product' do
    it 'returns the code of the product category itself' do
      described_class.create!(category: root, code: 'furniture')
      expect(described_class.for_product(product_in(root))).to eq('furniture')
    end

    it 'takes the code of the nearest ancestor when the category has none' do
      described_class.create!(category: root, code: 'furniture')
      described_class.create!(category: branch, code: 'tools')
      expect(described_class.for_product(product_in(leaf))).to eq('tools')
    end

    it 'falls back to a distant ancestor when no closer one has a code' do
      described_class.create!(category: root, code: 'furniture')
      expect(described_class.for_product(product_in(leaf))).to eq('furniture')
    end

    it 'returns nil when the categories give no code' do
      expect(described_class.for_product(product_in(leaf))).to be_nil
    end

    it 'returns nil when the product has no category' do
      expect(described_class.for_product(product_in)).to be_nil
    end

    it 'returns nil when two categories give different codes' do
      described_class.create!(category: root, code: 'furniture')
      described_class.create!(category: leaf, code: 'tools')
      other = create(:category, name: 'Other')
      described_class.create!(category: other, code: 'books')
      expect(described_class.for_product(product_in(leaf, other))).to be_nil
    end

    it 'accepts two categories that give the same code' do
      described_class.create!(category: root, code: 'furniture')
      other = create(:category, name: 'Other', parent: root)
      expect(described_class.for_product(product_in(leaf, other))).to eq('furniture')
    end
  end
end
