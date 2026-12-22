require_relative 'lifecycle_context'

RSpec.describe ConnectMarket::Installments::Hold do
  include_context 'installment lifecycle'

  def stock_reservations(enabled)
    allow(Spree::StorePreferences).to receive(:read).and_call_original
    allow(Spree::StorePreferences).to receive(:read).with(anything, :stock_reservations_enabled).and_return(enabled)
  end

  it 'keeps the goods held for more than ten minutes after the contract opens' do
    session = open_contract

    described_class.extend(session)

    expect(Spree::StockReservation.for_order(order).minimum(:expires_at)).to be > 10.minutes.from_now
  end

  it 'does not revive an expired hold once the goods were sold to someone else' do
    session = open_contract
    Spree::StockReservation.for_order(order).update_all(expires_at: 1.minute.ago)
    stock_level.set_count_on_hand(0)

    expect(described_class.extend(session)).to be(false)
  end

  # The hold runs out first, so the extension must count the stock again.
  def run_out_of_hold(session)
    Spree::StockReservation.for_order(order).update_all(expires_at: 1.minute.ago)
    session
  end

  it 'extends without holding when the variant does not track stock' do
    session = run_out_of_hold(open_contract)
    stock_level.set_count_on_hand(0)
    product.default_variant.update!(track_inventory: false)

    expect(described_class.extend(session)).to be(true)
  end

  it 'extends for a backorderable shelf even with no stock on hand' do
    session = run_out_of_hold(open_contract)
    stock_level.set_count_on_hand(0)
    stock_level.update!(backorderable: true)

    expect(described_class.extend(session)).to be(true)
  end

  it 'refuses when there is no stock on hand' do
    session = run_out_of_hold(open_contract)
    stock_level.set_count_on_hand(0)

    expect(described_class.extend(session)).to be(false)
  end

  it 'refuses when one of two lines is sold out, even though the other line is still held' do
    second = create(:product, store:, seller:, categories: [category], price: 500)
    stock_location.stock_level_or_create(second.default_variant).adjust_count_on_hand(10)
    create(:line_item, order:, variant: second.default_variant, quantity: 1, price: 500)
    order.reload.recalculate_totals!
    session = open_contract
    Spree::StockReservation.for_order(order).update_all(expires_at: 1.minute.ago)
    stock_location.stock_level_or_create(second.default_variant).set_count_on_hand(0)

    expect(described_class.extend(session)).to be(false)
  end

  it 'extends when reservations are off and the goods are in stock' do
    stock_reservations(false)
    session = open_contract

    expect(described_class.extend(session)).to be(true)
    expect(Spree::StockReservation.for_order(order)).to be_empty
  end
end
