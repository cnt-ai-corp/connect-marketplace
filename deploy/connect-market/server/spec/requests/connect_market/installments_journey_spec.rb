require 'rails_helper'
require 'spree/api/testing_support/v3/base'

# The whole instalment path over HTTP: the cart, the payment session, the
# buyer's signature at the gateway, placement, shipment and the refusals.
# The gateway client is the only stub; Hold, Unwind, Sync, the guards and the
# workflows are the real ones.
RSpec.describe 'Buying in instalments from cart to shipment', type: :request do
  include ActiveSupport::Testing::TimeHelpers

  let!(:store) { create(:store, default: true).tap { |shop| create(:market, store: shop, currency: 'RUB') } }
  let(:seller) { create(:seller, :approved, store:, name: 'MOVLAEV') }
  let(:category) { create(:category, name: 'Phones') }
  let(:product) do
    create(:product, store:, seller:, categories: [category], price: 500).tap do |item|
      item.default_variant.set_price('RUB', BigDecimal('500'))
    end
  end
  let(:variant) { product.default_variant }
  let!(:stock_location) { create(:stock_location, seller:, store:, default: true, backorderable_default: false) }
  let(:stock_level) { stock_location.stock_level_or_create(variant) }
  let(:api_key) { create(:api_key, :publishable, store:) }
  let(:client) { FakeInstallmentsClient.new }
  let!(:gateway) do
    ConnectMarket::Installments::Gateway.create!(store:, name: 'Рассрочка', active: true,
                                                 storefront_visible: true, capture_method: 'manual')
  end
  let!(:account) do
    ConnectMarket::Installments::Account.create!(seller:, merchant_id: 'merchant-1', status: 'approved', enabled: true)
  end
  let!(:category_code) { ConnectMarket::Installments::CategoryCode.create!(category:, code: 'electronics') }

  before do
    @installment_previous = [ConnectMarket::Installments::Audience.mode,
                             ConnectMarket::Installments::Client.adapter,
                             ENV.fetch('CONNECT_STOREFRONT_URL', nil)]
    ConnectMarket::Installments::Audience.mode = 'live'
    ConnectMarket::Installments::Client.adapter = client
    ENV['CONNECT_STOREFRONT_URL'] = 'https://market.example'
    # The flat rate is kept in the store's currency, or no shipping rate is offered in RUB.
    create(:delivery_method, seller:, calculator: build(:shipping_calculator, preferred_currency: 'RUB'))
    stock_level.adjust_count_on_hand(10)
  end

  after do
    mode, adapter, url = @installment_previous
    ConnectMarket::Installments::Audience.mode = mode
    ConnectMarket::Installments::Client.adapter = adapter
    ENV['CONNECT_STOREFRONT_URL'] = url
  end

  def guest_headers(cart)
    { 'x-spree-api-key' => api_key.token, 'x-spree-token' => cart.token, 'Content-Type' => 'application/json' }
  end

  def seller_headers
    seller_user = create(:admin_user, :without_admin_role).tap { |user| seller.add_user(user) }
    token = Spree::Api::V3::TestingSupport.generate_jwt(seller_user, audience: Spree::Api::V3::JwtAuthentication::JWT_AUDIENCE_SELLER)
    { 'Authorization' => "Bearer #{token}", 'X-Spree-Seller-Id' => seller.prefixed_id, 'Content-Type' => 'application/json' }
  end

  # A guest basket ready to pay, with one line per given variant.
  def guest_cart(*variants)
    variants = [variant] if variants.empty?
    cart = create(:cart_with_line_items, customer: nil, store:, currency: 'RUB', line_items_count: 0)
    variants.each { |line_variant| create(:line_item, order: cart, variant: line_variant, quantity: 1, price: 500) }
    cart.update!(email: 'buyer@example.com', ship_address: create(:address), bill_address: create(:address))
    prepare_delivery(cart)
    cart
  end

  # Rebuilding the fulfillments drops their selected rates, so each one is chosen again.
  def prepare_delivery(cart)
    cart.rebuild_fulfillments!
    cart.set_fulfillments_cost
    cart.reload.recalculate_totals!
    cart.fulfillments.reload.each do |fulfillment|
      rate = fulfillment.delivery_rates.first
      raise "no delivery rate offered for fulfillment #{fulfillment.prefixed_id}" if rate.nil?

      fulfillment.update!(selected_delivery_rate_id: rate.id)
    end
    cart.reload.recalculate_totals!
  end

  # The buyer opens the contract: the storefront asks for a payment session.
  def open_session(cart)
    post "/api/v3/store/carts/#{cart.prefixed_id}/payment_sessions",
         params: { payment_method_id: gateway.prefixed_id }.to_json, headers: guest_headers(cart)
    expect(response).to have_http_status(:created), response.body
    cart.payment_sessions.sole
  end

  def complete_session(cart, session)
    patch "/api/v3/store/carts/#{cart.prefixed_id}/payment_sessions/#{session.prefixed_id}/complete",
          headers: guest_headers(cart)
  end

  def pay(cart, method)
    post "/api/v3/store/carts/#{cart.prefixed_id}/payments",
         params: { payment_method_id: method.prefixed_id }.to_json, headers: guest_headers(cart)
    expect(response).to have_http_status(:created), response.body
  end

  # The gateway's own call back to us after the buyer has signed.
  def deliver_webhook(session, event_id: 'evt-1')
    body = { id: event_id, operation_id: session.external_id, occurred_at: Time.current.iso8601 }.to_json
    post "/api/v3/webhooks/payments/#{gateway.prefixed_id}",
         params: body, headers: { 'CONTENT_TYPE' => 'application/json', 'X-Test-Signature' => 'valid' }
  end

  # The gateway's cancel takes effect on its side, as it does in production.
  def gateway_cancels_on_request(session)
    operation_id = session.external_id
    allow(client).to receive(:cancel).and_wrap_original do |original, id, **options|
      result = original.call(id, **options)
      client.set(operation_id, state: 'canceled')
      result
    end
  end

  def placed_orders
    Spree::Order.where(store:, status: 'placed')
  end

  def ship(order)
    perform_enqueued_jobs do
      order.fulfillments.each do |fulfillment|
        patch "/api/v3/seller/orders/#{order.prefixed_id}/fulfillments/#{fulfillment.prefixed_id}/fulfill", headers: seller_headers
        expect(response).to have_http_status(:ok), response.body
      end
    end
  end

  def handover_calls
    client.calls.count { |call| call.first == :fulfill }
  end

  describe 'the buyer pays in instalments' do
    it 'places one order, authorized and not taken, once the gateway reports the contract completed' do
      cart = guest_cart
      session = open_session(cart)
      client.set(session.external_id, state: 'completed')

      complete_session(cart, session)

      expect(response).to have_http_status(:ok), response.body
      expect(placed_orders.count).to eq(1)
      expect(placed_orders.sole.payment_status).to eq('authorized')
      expect(Spree::StockReservation.for_order(cart)).to be_empty
    end

    it 'creates no second order or payment when the completion and the webhook repeat' do
      cart = guest_cart
      session = open_session(cart)
      client.set(session.external_id, state: 'completed')
      complete_session(cart, session)
      order = placed_orders.sole

      complete_session(cart, session)
      perform_enqueued_jobs { deliver_webhook(session) }

      expect(placed_orders.count).to eq(1)
      expect(order.payments.valid.count).to eq(1)
    end

    it 'takes the whole payment once the goods have gone out, and pays no seller transfer' do
      cart = guest_cart
      session = open_session(cart)
      client.set(session.external_id, state: 'completed')
      complete_session(cart, session)
      order = placed_orders.sole

      expect { ship(order) }.not_to change(Spree::SellerTransfer, :count)

      payment = order.payments.valid.sole
      expect(handover_calls).to eq(1)
      expect(payment.reload).to be_completed
      expect(payment.amount).to eq(order.total)
      expect(stock_level.reload.count_on_hand).to eq(9)
    end
  end

  describe 'a basket shipped in two parcels' do
    let(:second_product) { create(:product, store:, seller:, categories: [category], price: 500) }
    let(:second_location) { create(:stock_location, seller:, store:, default: false, backorderable_default: false) }

    before do
      second_location.stock_level_or_create(second_product.default_variant).adjust_count_on_hand(10)
    end

    it 'sends one handover notice and takes the payment once on the whole sum' do
      cart = guest_cart(variant, second_product.default_variant)
      session = open_session(cart)
      client.set(session.external_id, state: 'completed')
      complete_session(cart, session)
      order = placed_orders.sole
      expect(order.fulfillments.count).to eq(2)

      expect { ship(order) }.not_to change(Spree::SellerTransfer, :count)

      expect(handover_calls).to eq(1)
      payment = order.payments.valid.sole
      expect(payment.reload).to be_completed
      expect(payment.amount).to eq(order.total)
    end
  end

  describe 'a contract that cannot be placed' do
    it 'cancels the contract once the basket changed after the buyer signed' do
      cart = guest_cart
      session = open_session(cart)
      gateway_cancels_on_request(session)
      client.set(session.external_id, state: 'completed')
      cart.line_items.first.update!(quantity: 2)
      prepare_delivery(cart)

      complete_session(cart, session)
      perform_enqueued_jobs { ConnectMarket::Installments::ReconcileJob.perform_now }

      expect(placed_orders).to be_empty
      expect(client.calls.count { |call| call.first == :cancel }).to eq(1)
    end

    it 'cancels the contract once the goods were bought after the hold ran out, and leaves the basket usable' do
      cart = guest_cart
      session = open_session(cart)
      gateway_cancels_on_request(session)
      client.set(session.external_id, state: 'completed')
      Spree::StockReservation.for_order(cart).update_all(expires_at: 1.minute.ago)
      stock_level.set_count_on_hand(0)

      complete_session(cart, session)
      expect(placed_orders).to be_empty
      travel 21.minutes do
        perform_enqueued_jobs { ConnectMarket::Installments::ReconcileJob.perform_now }
      end

      expect(placed_orders).to be_empty
      expect(client.calls.count { |call| call.first == :cancel }).to eq(1)
      get "/api/v3/store/carts/#{cart.prefixed_id}", headers: guest_headers(cart)
      expect(response).to have_http_status(:ok)
      expect(cart.reload.completed_at).to be_nil
    end
  end

  describe 'the seller cancels before dispatch' do
    it 'cancels the contract at the gateway once, returns the goods to the shelf and credits nobody' do
      cart = guest_cart
      session = open_session(cart)
      gateway_cancels_on_request(session)
      client.set(session.external_id, state: 'completed')
      complete_session(cart, session)
      order = placed_orders.sole
      expect(stock_level.reload.available_count).to eq(9)
      reason = create(:order_cancellation_reason, store:)

      patch "/api/v3/seller/orders/#{order.prefixed_id}/cancel",
            params: { cancel_reason_id: reason.prefixed_id }.to_json, headers: seller_headers

      expect(response).to have_http_status(:ok), response.body
      expect(order.reload.status).to eq('canceled')
      expect(client.calls.count { |call| call.first == :cancel }).to eq(1)
      expect(stock_level.reload.available_count).to eq(10)
      expect(Spree::SellerTransfer.count).to eq(0)
    end
  end

  describe 'after dispatch' do
    it 'asks the gateway to return the goods, and leaves the refund requested' do
      cart = guest_cart
      session = open_session(cart)
      client.set(session.external_id, state: 'completed')
      complete_session(cart, session)
      order = placed_orders.sole
      ship(order)
      payment = order.payments.valid.sole.reload

      result = Spree.refund_create_workflow.call(
        payment: payment,
        reason: Spree::RefundReason.order_canceled_reason(store),
        refunder: nil
      )

      expect(result).to be_success
      expect(result.value.status).to eq('requested')
      expect(client.calls).to include([:return_goods, payment.response_code, "#{payment.response_code}-return"])
      expect(client.calls.map(&:first)).not_to include(:cancel)
    end
  end

  describe 'a declined instalment' do
    it 'keeps the basket, and the buyer pays another way' do
      cart = guest_cart
      session = open_session(cart)
      client.set(session.external_id, state: 'declined')
      complete_session(cart, session)
      check_method = create(:check_payment_method, store:)

      pay(cart, check_method)
      post "/api/v3/store/carts/#{cart.prefixed_id}/complete", headers: guest_headers(cart)

      expect(response).to have_http_status(:ok), response.body
      expect(placed_orders.count).to eq(1)
      expect(placed_orders.sole.payments.valid.map { |payment| payment.payment_method.type }).to eq([check_method.type])
    end
  end
end
