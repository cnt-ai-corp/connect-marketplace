require 'rails_helper'
require 'rake'
require 'spree/api/testing_support/v3/base'

RSpec.describe 'Paying the seller directly' do
  let!(:store) { create(:store, default: true) }
  let(:seller) { create(:seller, :approved, store: store, name: 'MOVLAEV') }
  let(:other_seller) { create(:seller, :approved, store: store, name: 'Other') }
  let!(:stock_location) { create(:stock_location, seller: seller, default: true, backorderable_default: false) }
  let(:product) { create(:product, store: store, seller: seller, price: 12) }
  let(:variant) { product.default_variant }
  let(:stock_level) { stock_location.stock_level_or_create(variant) }
  let(:api_key) { create(:api_key, :publishable, store: store) }
  let!(:direct_method) do
    ConnectMarket::PaymentMethods::DirectToSeller.create!(
      store: store, name: 'По договорённости с продавцом', active: true, storefront_visible: true, capture_method: 'manual'
    )
  end

  before do
    stock_level.adjust_count_on_hand(10)
  end

  # The product sells from its own seller's stock, so that seller needs a location with stock.
  # A seller's package is quoted only by that seller's own delivery methods, so each seller
  # needs one too; the operator's methods are not offered to seller packages.
  def add_item(cart, item_seller)
    item_product = create(:product, store: store, seller: item_seller, price: 12)
    location = Spree::StockLocation.find_by(seller: item_seller) ||
               create(:stock_location, seller: item_seller, default: true, backorderable_default: false)
    create(:delivery_method, seller: item_seller) unless Spree::DeliveryMethod.exists?(seller_id: item_seller.id)
    location.stock_level_or_create(item_product.default_variant).adjust_count_on_hand(10)
    create(:line_item, order: cart, variant: item_product.default_variant, quantity: 1)
    cart.reload
  end

  # A guest basket that is ready to complete, with one line per given seller.
  def guest_cart(*item_sellers)
    cart = create(:cart_with_line_items, customer: nil, store: store, line_items_count: 0)
    item_sellers.each { |item_seller| add_item(cart, item_seller) }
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

  def guest_headers(cart)
    { 'x-spree-api-key' => api_key.token, 'x-spree-token' => cart.token, 'Content-Type' => 'application/json' }
  end

  def pay(cart, method)
    post "/api/v3/store/carts/#{cart.prefixed_id}/payments",
         params: { payment_method_id: method.prefixed_id }.to_json, headers: guest_headers(cart)
    expect(response).to have_http_status(:created), response.body
  end

  def complete(cart)
    post "/api/v3/store/carts/#{cart.prefixed_id}/complete", headers: guest_headers(cart)
  end

  def placed_orders
    Spree::Order.where(store: store, status: 'placed')
  end

  def seller_headers
    seller_user = create(:admin_user, :without_admin_role).tap { |user| seller.add_user(user) }
    token = Spree::Api::V3::TestingSupport.generate_jwt(seller_user, audience: Spree::Api::V3::JwtAuthentication::JWT_AUDIENCE_SELLER)
    { 'Authorization' => "Bearer #{token}", 'X-Spree-Seller-Id' => seller.prefixed_id, 'Content-Type' => 'application/json' }
  end

  def ship(order)
    fulfillment = order.fulfillments.first
    perform_enqueued_jobs do
      patch "/api/v3/seller/orders/#{order.prefixed_id}/fulfillments/#{fulfillment.prefixed_id}/fulfill", headers: seller_headers
    end
    expect(response).to have_http_status(:ok)
  end

  describe 'the cart' do
    it 'offers the method for a basket of one seller' do
      cart = guest_cart(seller)

      get "/api/v3/store/carts/#{cart.prefixed_id}", headers: guest_headers(cart)

      expect(response).to have_http_status(:ok)
      types = JSON.parse(response.body)['payment_methods'].map { |method| method['type'] }
      expect(types).to include('direct_to_seller')
    end

    it 'does not offer the method for a basket of two sellers' do
      cart = guest_cart(seller, other_seller)

      get "/api/v3/store/carts/#{cart.prefixed_id}", headers: guest_headers(cart)

      expect(response).to have_http_status(:ok)
      types = JSON.parse(response.body)['payment_methods'].map { |method| method['type'] }
      expect(types).not_to include('direct_to_seller')
    end
  end

  describe 'checkout' do
    it 'places one order, paid by agreement, with the payment authorized' do
      cart = guest_cart(seller)
      pay(cart, direct_method)
      expect(response).to have_http_status(:created)

      complete(cart)

      expect(response).to have_http_status(:ok)
      expect(placed_orders.count).to eq(1)
      expect(placed_orders.first.payment_status).to eq('authorized')
    end

    it 'refuses to place the order once a second seller joins the basket' do
      cart = guest_cart(seller)
      pay(cart, direct_method)
      expect(response).to have_http_status(:created)
      add_item(cart, other_seller)
      prepare_delivery(cart)
      # Payments are not resized when the basket grows, so checkout would ask for a payment
      # before the guard runs. This is the state the guard exists for: the direct payment
      # already covers the whole two-seller basket.
      cart.payments.valid.first.update_column(:amount, cart.reload.total)

      complete(cart)

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.body).to include(I18n.t('connect_market.errors.direct_payments.several_sellers'))
      expect(placed_orders).to be_empty
    end
  end

  describe 'the seller transfer' do
    it 'creates no transfer when the order paid directly is shipped' do
      cart = guest_cart(seller)
      pay(cart, direct_method)
      complete(cart)
      order = placed_orders.sole

      expect { ship(order) }.not_to change(Spree::SellerTransfer, :count)
    end

    it 'credits the seller when an ordinary order paid another way is shipped' do
      check_method = create(:check_payment_method, store: store)
      cart = guest_cart(seller)
      pay(cart, check_method)
      complete(cart)
      order = placed_orders.sole

      expect { ship(order) }.to change(Spree::SellerTransfer, :count).by(1)
    end

    it 'creates no transfer for an order placed from the seller site' do
      site = ConnectMarket::SellerSites::Provision.call(seller: seller, domain: 'movlaev.example.test', code: 'movlaev')
      site.channel.add_products([product.id])
      site_key = create(:api_key, :publishable, store: store, channel: site.channel)

      post '/api/v3/store/connect/orders',
           params: { reference: 'ABC123', messenger: 'whatsapp', items: [{ variant_id: variant.prefixed_id, quantity: 1 }] }.to_json,
           headers: { 'x-spree-api-key' => site_key.token, 'Content-Type' => 'application/json' }
      expect(response).to have_http_status(:created)
      order = Spree::Order.find_by!(number: JSON.parse(response.body)['data']['number'])

      expect { ship(order) }.not_to change(Spree::SellerTransfer, :count)
    end
  end

  describe 'the placement guard' do
    let(:workflow_class) do
      Struct.new(:cart, :errors) do
        attr_reader :rejected

        def reject!(*)
          @rejected = true
        end
      end
    end

    it 'refuses a placement with a chosen direct method after a second seller was added' do
      cart = guest_cart(seller)
      cart.payments.create!(payment_method: direct_method, amount: cart.total)
      add_item(cart, other_seller)

      workflow = workflow_class.new(cart, ActiveModel::Errors.new(cart))
      ConnectMarket::PaymentMethods::GuardDirectPlacement.new.call(workflow)

      expect(workflow.rejected).to be(true)
      expect(workflow.errors.messages[:base]).to include(I18n.t('connect_market.errors.direct_payments.several_sellers'))
    end

    it 'lets a placement pass while the basket still has one seller' do
      cart = guest_cart(seller)
      cart.payments.create!(payment_method: direct_method, amount: cart.total)

      workflow = workflow_class.new(cart, ActiveModel::Errors.new(cart))
      ConnectMarket::PaymentMethods::GuardDirectPlacement.new.call(workflow)

      expect(workflow.rejected).to be_nil
    end
  end

  describe 'connect_market:direct_payment:enable' do
    before do
      Rails.application.load_tasks unless Rake::Task.task_defined?('connect_market:direct_payment:enable')
    end

    it 'creates the method once however often it runs' do
      task = Rake::Task['connect_market:direct_payment:enable']

      2.times do
        task.reenable
        capture_stdout { task.invoke }
      end

      methods = store.payment_methods.where(type: ConnectMarket::PaymentMethods::DirectToSeller.name)
      expect(methods.count).to eq(1)
      expect(methods.first.name).to eq('По договорённости с продавцом')
    end
  end

  describe 'cancelling a directly paid order' do
    it 'lets the seller cancel it the ordinary way' do
      cart = guest_cart(seller)
      pay(cart, direct_method)
      complete(cart)
      order = placed_orders.sole
      reason = create(:order_cancellation_reason, store: store)

      patch "/api/v3/seller/orders/#{order.prefixed_id}/cancel",
            params: { cancel_reason_id: reason.prefixed_id }.to_json, headers: seller_headers

      expect(response).to have_http_status(:ok)
      expect(order.reload.status).to eq('canceled')
    end
  end

  def capture_stdout
    original = $stdout
    $stdout = StringIO.new
    yield
  ensure
    $stdout = original
  end
end
