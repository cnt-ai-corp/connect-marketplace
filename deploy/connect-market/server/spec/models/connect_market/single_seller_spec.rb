require 'rails_helper'

RSpec.describe ConnectMarket::SingleSeller do
  let!(:store) { create(:store, default: true) }
  let(:seller) { create(:seller, :approved, store: store, name: 'First') }
  let(:other_seller) { create(:seller, :approved, store: store, name: 'Second') }
  let(:order) { create(:order, store: store) }

  def add_item(seller_for_product)
    product = create(:product, store: store, seller: seller_for_product)
    create(:line_item, order: order, variant: product.default_variant)
    order.reload
  end

  it 'returns the seller when every item belongs to one seller' do
    add_item(seller)
    add_item(seller)

    expect(described_class.for(order)).to eq(seller)
  end

  it 'returns nil when the basket holds two sellers' do
    add_item(seller)
    add_item(other_seller)

    expect(described_class.for(order)).to be_nil
  end

  it 'returns nil when an item has no seller' do
    add_item(nil)

    expect(described_class.for(order)).to be_nil
  end

  it 'returns nil when a seller item shares the basket with an item of the operator' do
    add_item(seller)
    add_item(nil)

    expect(described_class.for(order)).to be_nil
  end

  it 'returns nil for an empty basket' do
    expect(described_class.for(order)).to be_nil
  end

  it 'returns nil when store balance pays part of the basket' do
    add_item(seller)
    allow(order).to receive(:total_applied_store_credit).and_return(BigDecimal('1'))

    expect(described_class.for(order)).to be_nil
  end

  it 'returns nil when a gift card is applied' do
    add_item(seller)
    allow(order).to receive(:gift_card).and_return(Object.new)

    expect(described_class.for(order)).to be_nil
  end
end
