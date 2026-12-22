require_relative 'lifecycle_context'

RSpec.describe ConnectMarket::Installments::Hold do
  include_context 'installment lifecycle'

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
end
