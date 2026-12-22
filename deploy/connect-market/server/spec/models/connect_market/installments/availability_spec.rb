require 'rails_helper'

RSpec.describe ConnectMarket::Installments::Availability do
  let!(:store) { create(:store, default: true) }
  let(:seller) { create(:seller, :approved, store:) }
  let(:category) { create(:category, name: 'Phones') }
  let(:product) { create(:product, store:, categories: [category]) }
  let(:line) { double('line', product:) }
  let(:purchase) { double('purchase', currency: 'RUB', total: BigDecimal('1000'), line_items: [line]) }
  let(:account) do
    ConnectMarket::Installments::Account.create!(seller:, merchant_id: 'merchant-1', status: 'approved', enabled: true)
  end

  before do
    @previous_audience_mode = ConnectMarket::Installments::Audience.mode
    ConnectMarket::Installments::Audience.mode = 'live'
    ConnectMarket::Installments::Client.adapter = FakeInstallmentsClient.new
    ConnectMarket::Installments::CategoryCode.create!(category:, code: 'electronics')
    stub_const('ConnectMarket::SingleSeller', double('SingleSeller', for: seller))
    account
  end

  after do
    ConnectMarket::Installments::Client.adapter = nil
    ConnectMarket::Installments::Audience.mode = @previous_audience_mode
  end

  def check = described_class.call(purchase)

  it 'is ok when every condition holds, and returns the seller and the account' do
    result = check
    expect(result).to be_ok
    expect(result.reason).to be_nil
    expect(result.seller).to eq(seller)
    expect(result.account).to eq(account)
  end

  it 'says not configured when there is no gateway' do
    ConnectMarket::Installments::Client.adapter = nil
    expect(check.reason).to eq(:not_configured)
  end

  it 'says closed when the audience is off, even if everything else holds' do
    ConnectMarket::Installments::Audience.mode = 'off'
    expect(check.reason).to eq(:closed)
  end

  it 'says several sellers when the purchase has no single seller' do
    stub_const('ConnectMarket::SingleSeller', double('SingleSeller', for: nil))
    expect(check.reason).to eq(:several_sellers)
  end

  it 'says seller off when the seller has no account' do
    account.destroy!
    expect(check.reason).to eq(:seller_off)
  end

  it 'says seller off when the account is not usable' do
    account.update!(enabled: false)
    expect(check).not_to be_ok
    expect(check.reason).to eq(:seller_off)
  end

  it 'says category when a product has no installment code' do
    ConnectMarket::Installments::CategoryCode.delete_all
    expect(check.reason).to eq(:category)
  end

  it 'says category when a product has two codes' do
    other = create(:category, name: 'Books')
    ConnectMarket::Installments::CategoryCode.create!(category: other, code: 'books')
    product.categories << other
    expect(check.reason).to eq(:category)
  end

  it 'says currency when the purchase is not in roubles' do
    allow(purchase).to receive(:currency).and_return('USD')
    expect(check.reason).to eq(:currency)
  end

  it 'says amount when the total is not positive' do
    allow(purchase).to receive(:total).and_return(BigDecimal('0'))
    expect(check.reason).to eq(:amount)
  end
end
