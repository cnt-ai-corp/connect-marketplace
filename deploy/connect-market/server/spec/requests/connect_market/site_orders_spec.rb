require 'rails_helper'
require 'spree/api/testing_support/v3/base'

RSpec.describe 'Orders from a seller site' do
  let!(:store) { create(:store, default: true) }
  let(:seller) { create(:seller, :approved, store: store, name: 'MOVLAEV') }
  let(:seller_user) { create(:admin_user, :without_admin_role).tap { |user| seller.add_user(user) } }
  let(:seller_token) { Spree::Api::V3::TestingSupport.generate_jwt(seller_user, audience: Spree::Api::V3::JwtAuthentication::JWT_AUDIENCE_SELLER) }
  let(:seller_headers) { { 'Authorization' => "Bearer #{seller_token}", 'X-Spree-Seller-Id' => seller.prefixed_id } }
  let(:site) { ConnectMarket::SellerSites::Provision.call(seller: seller, domain: 'movlaev.example.test', code: 'movlaev') }
  let(:key) { create(:api_key, :publishable, store: store, channel: site.channel) }
  let!(:stock_location) { create(:stock_location, seller: seller, default: true, backorderable_default: false) }
  let(:product) { create(:product, store: store, seller: seller, price: 12) }
  let(:variant) { product.default_variant }
  let(:stock_level) { stock_location.stock_level_or_create(variant) }

  before do
    site.channel.add_products([product.id])
    stock_level.adjust_count_on_hand(10)
  end

  def store_post(body, api_key: key)
    post '/api/v3/store/connect/orders', params: body.to_json,
                                         headers: { 'x-spree-api-key' => api_key.token, 'Content-Type' => 'application/json' }
  end

  def body(reference: 'ABC123', messenger: 'whatsapp', items: [{ variant_id: nil, quantity: 2 }])
    items = items.map { |row| row[:variant_id].nil? ? row.merge(variant_id: variant.prefixed_id) : row }
    { reference: reference, messenger: messenger, items: items }
  end

  def site_orders_on_channel
    Spree::Order.where(channel: site.channel)
  end

  describe 'POST /api/v3/store/connect/orders' do
    it 'places a real order for the seller, reserves stock and ignores a price sent with the line' do
      store_post(body(items: [{ variant_id: variant.prefixed_id, quantity: 2, price: '0.01' }]))

      expect(response).to have_http_status(:created)
      data = JSON.parse(response.body)['data']
      expect(data).to include('reference' => 'ABC123', 'currency' => 'USD')
      expect(data.keys).to match_array(%w[number reference total currency])

      order = Spree::Order.find_by!(number: data['number'])
      expect(order.status).to eq('placed')
      expect(order.seller).to eq(seller)
      expect(order.channel).to eq(site.channel)
      expect(order.line_items.first.price).to eq(BigDecimal('12'))
      expect(stock_level.reload.available_count).to eq(8)
      expect(order.customer_note).to eq('Сайт movlaev.example.test, ABC123, WhatsApp')
      expect(order.email).to end_with('@no-email.id.cnt.me')
    end

    it 'answers the same reference again with the same order, whatever the messenger' do
      store_post(body)
      first = JSON.parse(response.body)['data']

      store_post(body(messenger: 'telegram'))

      expect(response).to have_http_status(:ok)
      expect(JSON.parse(response.body)['data']).to eq(first)
      expect(site_orders_on_channel.count).to eq(1)
    end

    it 'refuses bad input with 422 and leaves no order or claim behind' do
      other_seller = create(:seller, :approved, store: store, name: 'Other')
      foreign = create(:product, store: store, seller: other_seller)
      site.channel.add_products([foreign.id])
      off_site = create(:product, store: store, seller: seller)
      many = Array.new(51) { create(:product, store: store, seller: seller).default_variant.prefixed_id }

      bad_bodies = [
        body(items: [{ variant_id: foreign.default_variant.prefixed_id, quantity: 1 }]),
        body(items: [{ variant_id: off_site.default_variant.prefixed_id, quantity: 1 }]),
        body(items: [{ variant_id: variant.prefixed_id, quantity: 0 }]),
        body(items: [{ variant_id: variant.prefixed_id, quantity: 100 }]),
        body(items: [{ variant_id: variant.prefixed_id, quantity: '2.5' }]),
        body(items: many.map { |id| { variant_id: id, quantity: 1 } }),
        body(items: []),
        body(reference: 'abc'),
        body(messenger: 'sms')
      ]

      bad_bodies.each do |bad|
        store_post(bad)
        expect(response).to have_http_status(:unprocessable_content)
      end
      expect(site_orders_on_channel.count).to eq(0)
      expect(ConnectMarket::SiteOrder.count).to eq(0)
    end

    it 'refuses a quantity larger than the stock, and the same reference works once stock is back' do
      stock_level.adjust_count_on_hand(-9)

      store_post(body(items: [{ variant_id: variant.prefixed_id, quantity: 2 }]))
      expect(response).to have_http_status(:unprocessable_content)
      expect(site_orders_on_channel.count).to eq(0)
      expect(ConnectMarket::SiteOrder.count).to eq(0)

      stock_level.adjust_count_on_hand(4)
      store_post(body(items: [{ variant_id: variant.prefixed_id, quantity: 2 }]))
      expect(response).to have_http_status(:created)
    end

    it 'answers 404 for a key without a site' do
      plain_key = create(:api_key, :publishable, store: store)

      store_post(body, api_key: plain_key)

      expect(response).to have_http_status(:not_found)
    end

    it 'removes the draft and the claim when completion fails after the payment exists' do
      allow_any_instance_of(Spree::Orders::Complete).to receive(:split_by_seller).and_raise(StandardError, 'boom')

      expect { store_post(body) }.to raise_error(StandardError)

      expect(site_orders_on_channel.count).to eq(0)
      expect(ConnectMarket::SiteOrder.count).to eq(0)
      expect(Spree::Payment.count).to eq(0)
    end

    it 'lets the seller see the order with its code, and cancelling it gives the stock back' do
      store_post(body)
      order = Spree::Order.find_by!(number: JSON.parse(response.body)['data']['number'])
      expect(stock_level.reload.available_count).to eq(8)

      get '/api/v3/seller/orders', headers: seller_headers
      listed = JSON.parse(response.body)['data'].find { |row| row['id'] == order.prefixed_id }
      expect(listed['customer_note']).to eq('Сайт movlaev.example.test, ABC123, WhatsApp')

      reason = create(:order_cancellation_reason, store: store)
      patch "/api/v3/seller/orders/#{order.prefixed_id}/cancel", params: { cancel_reason_id: reason.prefixed_id }.to_json,
                                                                 headers: seller_headers.merge('Content-Type' => 'application/json')

      expect(response).to have_http_status(:ok)
      expect(order.reload.status).to eq('canceled')
      expect(stock_level.reload.available_count).to eq(10)
    end
  end

  describe 'paying the seller directly' do
    it 'ships an order from the site without crediting the seller' do
      store_post(body)
      order = Spree::Order.find_by!(number: JSON.parse(response.body)['data']['number'])
      fulfillment = order.fulfillments.first

      perform_enqueued_jobs do
        patch "/api/v3/seller/orders/#{order.prefixed_id}/fulfillments/#{fulfillment.prefixed_id}/fulfill",
              headers: seller_headers.merge('Content-Type' => 'application/json')
      end

      expect(response).to have_http_status(:ok)
      expect(order.reload.fulfillments.first).to be_shipped
      expect(Spree::SellerTransfer.where(order: order)).to be_empty
    end

    it 'still credits the seller for an ordinary order' do
      ordinary = create(:order, store: store, seller: seller)
      create(:line_item, order: ordinary, variant: variant)
      create(:fulfillment, order: ordinary, cart: nil, status: 'fulfilled', stock_location: stock_location)
      ordinary.update_columns(total: 100, status: 'placed', completed_at: Time.current)
      ordinary.reload

      expect { Spree.seller_transfer_create_workflow.call(order: ordinary) }.to change(Spree::SellerTransfer, :count).by(1)
    end

    it 'keeps the hidden payment method away from the storefront' do
      store_post(body)
      order = Spree::Order.find_by!(number: JSON.parse(response.body)['data']['number'])

      expect(order.payments.first.payment_method).to be_a(Spree::PaymentMethod::Check)
      expect(order.payments.first.payment_method.storefront_visible).to be(false)
      expect(order.payments.first.payment_method.capture_method).to eq('manual')
      expect(store.payment_methods.active.storefront_visible.pluck(:name)).not_to include('Оплата продавцу напрямую')
    end
  end
end
