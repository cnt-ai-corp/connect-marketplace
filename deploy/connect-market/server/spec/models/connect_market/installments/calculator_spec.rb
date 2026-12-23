require 'rails_helper'

RSpec.describe ConnectMarket::Installments::Calculator do
  include ActiveSupport::Testing::TimeHelpers

  let!(:store) { create(:store, default: true, default_currency: 'RUB', supported_currencies: 'RUB') }
  let(:seller) { create(:seller, :approved, store: store, name: 'Test seller') }
  let(:category) { create(:category, name: 'Phones') }
  let(:product) { create(:product, store: store, seller: seller, categories: [category]).tap { |item| item.default_variant.set_price('RUB', BigDecimal('500')) } }
  let(:variant) { product.default_variant }
  let(:client) { FakeInstallmentsClient.new }
  let!(:account) do
    ConnectMarket::Installments::Account.create!(seller: seller, merchant_id: 'merchant-1', status: 'approved', enabled: true)
  end
  let!(:coding) { ConnectMarket::Installments::CategoryCode.create!(category: category, code: 'electronics') }
  let(:lines) { [{ variant_id: variant.prefixed_id, quantity: 1 }] }
  let(:cache) { ActiveSupport::Cache::MemoryStore.new }

  before do
    ConnectMarket::Installments::Client.adapter = client
    allow(Rails).to receive(:cache).and_return(cache)
  end

  after do
    ConnectMarket::Installments::Client.adapter = nil
  end

  def calculate(line_rows = lines, acting_account: account)
    described_class.call(account: acting_account, lines: line_rows)
  end

  it 'sends the sum of the lines, with the quantity, in kopecks and the single category code' do
    other = create(:product, store: store, seller: seller, categories: [category]).tap { |item| item.default_variant.set_price('RUB', BigDecimal('250')) }

    calculate([{ variant_id: variant.prefixed_id, quantity: 2 }, { variant_id: other.default_variant.prefixed_id, quantity: 1 }])

    expect(client.calculator_calls.last).to eq(merchant_id: 'merchant-1', currency: 'RUB', price: 125_000, category: 'electronics')
  end

  it 'asks the gateway once for a repeat before valid_until, and again after it or for another price' do
    client.calculator_result = { valid_until: 5.minutes.from_now, options: [] }

    calculate
    calculate
    expect(client.calculator_calls.size).to eq(1)

    travel 6.minutes do
      calculate
    end
    expect(client.calculator_calls.size).to eq(2)

    calculate([{ variant_id: variant.prefixed_id, quantity: 2 }])
    expect(client.calculator_calls.size).to eq(3)
  end

  it 'keeps no answer that has already expired' do
    client.calculator_result = { valid_until: 1.minute.ago, options: [] }

    calculate
    calculate

    expect(client.calculator_calls.size).to eq(2)
  end

  it 'answers empty, without asking the gateway, when the lines have different category codes' do
    other_category = create(:category, name: 'Books')
    ConnectMarket::Installments::CategoryCode.create!(category: other_category, code: 'books')
    other = create(:product, store: store, seller: seller, categories: [other_category]).tap { |item| item.default_variant.set_price('RUB', BigDecimal('300')) }

    expect(calculate([{ variant_id: variant.prefixed_id, quantity: 1 }, { variant_id: other.default_variant.prefixed_id, quantity: 1 }]))
      .to eq(valid_until: nil, options: [])
    expect(client.calculator_calls).to be_empty
  end

  it 'answers empty, without asking the gateway, when a product has no category code' do
    uncoded = create(:product, store: store, seller: seller, categories: [create(:category, name: 'Plain')])
                .tap { |item| item.default_variant.set_price('RUB', BigDecimal('300')) }

    expect(calculate([{ variant_id: uncoded.default_variant.prefixed_id, quantity: 1 }])).to eq(valid_until: nil, options: [])
    expect(client.calculator_calls).to be_empty
  end

  it 'answers empty when the sum has a fraction of a kopeck' do
    fractional = create(:product, store: store, seller: seller, categories: [category])
                   .tap { |item| item.default_variant.set_price('RUB', BigDecimal('10.005')) }

    expect(calculate([{ variant_id: fractional.default_variant.prefixed_id, quantity: 1 }])).to eq(valid_until: nil, options: [])
    expect(client.calculator_calls).to be_empty
  end

  it 'answers empty when the account is missing or not usable' do
    account.update!(enabled: false)
    expect(calculate).to eq(valid_until: nil, options: [])

    expect(calculate(lines, acting_account: nil)).to eq(valid_until: nil, options: [])
    expect(client.calculator_calls).to be_empty
  end

  it 'answers empty when the gateway refuses the key' do
    allow(client).to receive(:calculator).and_raise(ConnectMarket::Installments::Client::Refused, 'revoked')

    expect(calculate).to eq(valid_until: nil, options: [])
  end

  it 'lets an unreachable gateway raise' do
    client.unavailable!

    expect { calculate }.to raise_error(ConnectMarket::Installments::Client::Unavailable)
  end
end
