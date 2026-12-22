require 'rails_helper'

RSpec.describe ConnectMarket::Installments::Fingerprint do
  def line(variant_id: 1, quantity: 1, price: '100')
    double('line', variant_id:, quantity:, price: BigDecimal(price))
  end

  def purchase(lines: [line], delivery: '0', discount: '0', total: '100', credit: '0', gift_card_id: nil)
    double('purchase', line_items: lines, delivery_total: BigDecimal(delivery), discount_total: BigDecimal(discount),
                       total: BigDecimal(total), currency: 'RUB', total_applied_store_credit: BigDecimal(credit),
                       gift_card_id:)
  end

  def digest_of(record) = described_class.for(record)

  it 'is the same for the same purchase' do
    expect(digest_of(purchase)).to eq(digest_of(purchase))
  end

  it 'does not depend on the order of the lines' do
    first = line(variant_id: 1)
    second = line(variant_id: 2, price: '50')
    expect(digest_of(purchase(lines: [first, second]))).to eq(digest_of(purchase(lines: [second, first])))
  end

  it 'changes when the quantity changes' do
    expect(digest_of(purchase(lines: [line(quantity: 2)]))).not_to eq(digest_of(purchase))
  end

  it 'changes when the price changes' do
    expect(digest_of(purchase(lines: [line(price: '101')]))).not_to eq(digest_of(purchase))
  end

  it 'changes when another item of the same price takes its place' do
    expect(digest_of(purchase(lines: [line(variant_id: 2)]))).not_to eq(digest_of(purchase))
  end

  it 'changes when the delivery changes' do
    expect(digest_of(purchase(delivery: '5'))).not_to eq(digest_of(purchase))
  end

  it 'changes when the discount changes' do
    expect(digest_of(purchase(discount: '-5'))).not_to eq(digest_of(purchase))
  end

  it 'changes when the store balance applied changes' do
    expect(digest_of(purchase(credit: '10'))).not_to eq(digest_of(purchase))
  end

  it 'changes when a gift card is applied' do
    expect(digest_of(purchase(gift_card_id: 7))).not_to eq(digest_of(purchase))
  end
end
