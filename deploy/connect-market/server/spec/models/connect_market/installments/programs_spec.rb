require 'rails_helper'

RSpec.describe ConnectMarket::Installments::Programs do
  let!(:store) { create(:store, default: true).tap { |shop| create(:market, store: shop, currency: 'RUB') } }
  let(:seller) { create(:seller, :approved, store:) }
  let(:category) { create(:category, name: 'Phones') }
  let(:product) { create(:product, store:, seller:, categories: [category]).tap { |item| item.default_variant.set_price('RUB', BigDecimal('500')) } }
  let(:client) { FakeInstallmentsClient.new }
  let(:order) do
    create(:order_with_line_items, store:, currency: 'RUB', line_items_price: BigDecimal('500'), variants: [product.default_variant])
  end

  before do
    @audience_mode = ConnectMarket::Installments::Audience.mode
    ConnectMarket::Installments::Audience.mode = 'live'
    ConnectMarket::Installments::Client.adapter = client
    ConnectMarket::Installments::CategoryCode.create!(category:, code: 'electronics')
    ConnectMarket::Installments::Account.create!(seller:, merchant_id: 'merchant-1', status: 'approved', enabled: true)
    allow(Rails).to receive(:cache).and_return(ActiveSupport::Cache::MemoryStore.new)
  end

  after do
    ConnectMarket::Installments::Client.adapter = nil
    ConnectMarket::Installments::Audience.mode = @audience_mode
  end

  describe '.call' do
    it 'lists the kinds the gateway offers for an open purchase' do
      expect(described_class.call(order).map { |row| row[:program] }).to eq(%w[bnpl])
    end

    it 'lists nothing when no gateway is described' do
      ConnectMarket::Installments::Client.adapter = nil

      expect(described_class.call(order)).to eq([])
    end

    it 'lists nothing for a completed purchase' do
      order.update_columns(completed_at: Time.current)

      expect(described_class.call(order.reload)).to eq([])
    end

    it 'lists nothing for a purchase that is not in roubles' do
      order.update_column(:currency, 'USD')

      expect(described_class.call(order.reload)).to eq([])
    end

    it 'raises when the gateway is down, and does not keep that answer' do
      client.unavailable!
      expect { described_class.call(order) }.to raise_error(ConnectMarket::Installments::Client::Unavailable)

      ConnectMarket::Installments::Client.adapter = FakeInstallmentsClient.new
      expect(described_class.call(order).map { |row| row[:program] }).to eq(%w[bnpl])
    end

    it 'lists nothing when the gateway refuses for good' do
      allow(client).to receive(:programs).and_raise(ConnectMarket::Installments::Client::Refused, 'refused')

      expect(described_class.call(order)).to eq([])
    end

    it 'keeps a successful answer for a minute, so many views ask the gateway once' do
      described_class.call(order)
      described_class.call(order)

      expect(client.program_calls.size).to eq(1)
    end
  end

  describe '.for_site' do
    it 'asks for the lines at their database prices, with no shipping or discount' do
      described_class.for_site(account: ConnectMarket::Installments::Account.find_by(seller:),
                               lines: [{ variant_id: product.default_variant.prefixed_id, quantity: 2 }])

      expect(client.program_calls.last).to include(currency: 'RUB', shipping_minor: 0, discount_minor: 0, merchant_id: 'merchant-1')
      expect(client.program_calls.last[:items].first).to include(category: 'electronics', quantity: 2, amount_minor: 100_000)
    end

    it 'lists nothing when a line has no installment category' do
      ConnectMarket::Installments::CategoryCode.delete_all

      expect(described_class.for_site(account: ConnectMarket::Installments::Account.find_by(seller:),
                                      lines: [{ variant_id: product.default_variant.prefixed_id, quantity: 1 }])).to eq([])
      expect(client.program_calls).to be_empty
    end

    it 'raises when the gateway is down, so the site can say so' do
      client.unavailable!

      expect do
        described_class.for_site(account: ConnectMarket::Installments::Account.find_by(seller:),
                                 lines: [{ variant_id: product.default_variant.prefixed_id, quantity: 1 }])
      end.to raise_error(ConnectMarket::Installments::Client::Unavailable)
    end

    it 'lists nothing when the gateway refuses for good' do
      allow(client).to receive(:programs).and_raise(ConnectMarket::Installments::Client::Refused, 'refused')

      expect(described_class.for_site(account: ConnectMarket::Installments::Account.find_by(seller:),
                                      lines: [{ variant_id: product.default_variant.prefixed_id, quantity: 1 }])).to eq([])
    end

    it 'lists nothing when no gateway is described' do
      ConnectMarket::Installments::Client.adapter = nil

      expect(described_class.for_site(account: ConnectMarket::Installments::Account.find_by(seller:),
                                      lines: [{ variant_id: product.default_variant.prefixed_id, quantity: 1 }])).to eq([])
    end
  end
end
