require 'rails_helper'

# Shared setup for the installment lifecycle specs: a real order whose goods
# sit on the seller's stock, a coded category, an approved account and the
# installment gateway. FakeInstallmentsClient is the only stub.
RSpec.shared_context 'installment lifecycle' do
  let!(:store) { create(:store, default: true, default_currency: 'RUB', supported_currencies: 'RUB') }
  let(:seller) { create(:seller, :approved, store:) }
  let(:category) { create(:category, name: 'Phones') }
  let(:product) { create(:product, store:, seller:, categories: [category], price: 500) }
  let!(:stock_location) { create(:stock_location, seller:, store:, default: true, backorderable_default: false) }
  let(:stock_level) { stock_location.stock_level_or_create(product.default_variant) }
  let!(:account) do
    ConnectMarket::Installments::Account.create!(seller:, merchant_id: 'merchant-1', status: 'approved', enabled: true)
  end
  let!(:category_code) { ConnectMarket::Installments::CategoryCode.create!(category:, code: 'electronics') }
  let!(:gateway) do
    ConnectMarket::Installments::Gateway.create!(store:, name: 'Рассрочка', active: false,
                                                 storefront_visible: true, capture_method: 'manual')
  end
  let(:client) { FakeInstallmentsClient.new }
  let(:order) do
    create(:order_with_line_items, store:, currency: 'RUB', line_items_price: BigDecimal('500'),
                                   variants: [product.default_variant])
  end

  before do
    @installment_previous = [ConnectMarket::Installments::Audience.mode,
                             ConnectMarket::Installments::Client.adapter,
                             ENV.fetch('CONNECT_STOREFRONT_URL', nil)]
    ConnectMarket::Installments::Audience.mode = 'live'
    ConnectMarket::Installments::Client.adapter = client
    ENV['CONNECT_STOREFRONT_URL'] = 'https://market.example'
    # A delivery origin group with no named locations ships from any location, so
    # the seller's stock can be allocated to the order.
    create(:delivery_origin_group, delivery_profile: product.delivery_profile)
    create(:delivery_method, seller:, store:)
    stock_level.update!(backorderable: false)
    stock_level.adjust_count_on_hand(10)
  end

  after do
    mode, adapter, url = @installment_previous
    ConnectMarket::Installments::Audience.mode = mode
    ConnectMarket::Installments::Client.adapter = adapter
    ENV['CONNECT_STOREFRONT_URL'] = url
  end

  # A contract the buyer has opened for the order, with its operation at the gateway.
  def open_contract(purchase = order)
    gateway.create_payment_session(order: purchase).reload
  end

  # A contract the buyer has paid with: the session plus its installment payment.
  def paid_contract(purchase = order)
    session = open_contract(purchase)
    purchase.payments.create!(payment_method: gateway, amount: purchase.total,
                              response_code: operation_of(session).operation_id)
    session
  end

  def operation_of(session)
    session.reload.installment_operation
  end

end
