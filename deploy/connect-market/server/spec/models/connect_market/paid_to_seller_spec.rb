require 'rails_helper'

RSpec.describe ConnectMarket::PaidToSeller do
  let!(:store) { create(:store, default: true) }
  let(:seller) { create(:seller, :approved, store: store, name: 'MOVLAEV') }
  let(:order) { create(:order, store: store, seller: seller) }
  let(:direct_method) do
    ConnectMarket::PaymentMethods::DirectToSeller.create!(
      store: store, name: 'По договорённости с продавцом', active: true, storefront_visible: true, capture_method: 'manual'
    )
  end

  it 'is false for an ordinary order' do
    expect(described_class.order?(order)).to be(false)
  end

  it 'is true for an order from the seller site' do
    site = ConnectMarket::SellerSites::Provision.call(seller: seller, domain: 'movlaev.example.test', code: 'movlaev')
    ConnectMarket::SiteOrder.create!(seller_site: site, reference: 'ABC123', messenger: 'whatsapp', order: order)

    expect(described_class.order?(order)).to be(true)
  end

  it 'is true when a valid payment uses a method that is paid to the seller' do
    product = create(:product, store: store, seller: seller, price: 12)
    create(:line_item, order: order, variant: product.default_variant, quantity: 1)
    create(:payment, order: order, payment_method: direct_method, amount: order.total, source: nil)

    expect(described_class.order?(order.reload)).to be(true)
  end

  it 'is false when the payment method does not say it is paid to the seller' do
    check_method = create(:check_payment_method, store: store)
    create(:payment, order: order, payment_method: check_method, amount: order.total)

    expect(described_class.order?(order.reload)).to be(false)
  end
end
