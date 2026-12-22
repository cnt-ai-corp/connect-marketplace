require 'rails_helper'

RSpec.describe ConnectMarket::Installments::RequestBuilder do
  let!(:store) { create(:store, default: true) }
  let(:category) { create(:category, name: 'Phones') }
  let(:product) { create(:product, store:, name: 'Phone', categories: [category]) }
  let(:account) { double('account', merchant_id: 'merchant-1') }
  let(:line) { double('line', product:, name: 'Phone', quantity: 2, price: BigDecimal('499.50')) }
  let(:delivery) { BigDecimal('150') }
  let(:discount) { BigDecimal('-50.25') }
  let(:total) { BigDecimal('1098.75') }
  let(:purchase) do
    double('purchase', line_items: [line], delivery_total: delivery, discount_total: discount, total:,
                       currency: 'RUB', prefixed_id: 'cart_abc')
  end

  before { ConnectMarket::Installments::CategoryCode.create!(category:, code: 'electronics') }

  def request_for = described_class.call(purchase, account:, return_url: 'https://market.example/result')

  it 'builds the request with whole kopecks and the discount as a positive amount' do
    expect(request_for).to eq(
      merchant_id: 'merchant-1',
      order_reference: 'cart_abc',
      program: nil,
      currency: 'RUB',
      items: [{ title: 'Phone', category: 'electronics', quantity: 2, amount_minor: 99_900 }],
      shipping_minor: 15_000,
      discount_minor: 5_025,
      amount_minor: 109_875,
      return_url: 'https://market.example/result',
      expires_in: 1800
    )
  end

  it 'keeps the request amount equal to the items plus shipping minus discount' do
    request = request_for
    expect(request[:items].sum { |row| row[:amount_minor] } + request[:shipping_minor] - request[:discount_minor])
      .to eq(request[:amount_minor])
  end

  it 'raises when the total has a part the request does not show, such as tax' do
    allow(purchase).to receive(:total).and_return(BigDecimal('1108.75'))
    expect { request_for }.to raise_error(Spree::Core::GatewayError)
  end

  it 'raises when an amount has a fraction of a kopeck' do
    allow(line).to receive(:price).and_return(BigDecimal('499.505'))
    allow(line).to receive(:quantity).and_return(1)
    expect { request_for }.to raise_error(Spree::Core::GatewayError)
  end

  it 'raises when a product has no installment code' do
    ConnectMarket::Installments::CategoryCode.delete_all
    expect { request_for }.to raise_error(Spree::Core::GatewayError)
  end
end
