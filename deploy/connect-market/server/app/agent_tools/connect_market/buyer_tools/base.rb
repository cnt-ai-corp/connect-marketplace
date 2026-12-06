module ConnectMarket
  module BuyerTools
    # Shared by every buyer tool. A buyer holds no store permission keys, so
    # `permitted?` is always true here: the Store API checks ownership on each
    # call, made with the buyer's own OAuth token, so a tool cannot reach
    # another customer's cart, orders or addresses.
    class Base < Spree::AgentTool
      STOREFRONT_PATH = '/ru/ru'.freeze
      ADDRESS_FIELDS = %w[first_name last_name company address1 address2 city postal_code phone
                          country_code state_code state_name].freeze
      NO_CART = 'The buyer has no cart yet. Add an item first with add_to_cart.'.freeze

      class_attribute :toolset, instance_accessor: false, default: :catalog
      audience :store

      def permitted?
        true
      end

      private

      def api(method, path, params: {}, body: nil)
        ConnectMarket::BuyerMcp::ApiDispatch.new(context).call(method: method, path: path, params: params, body: body)
      end

      # A path segment from a caller's argument. The escaping keeps a value
      # such as "../carts" from reaching another route.
      def segment(value)
        ERB::Util.url_encode(value.to_s)
      end

      # The id of the buyer's newest open cart, or nil. The list does not
      # advance checkout, so a cart read for its delivery options uses `load_cart`.
      def current_cart_id
        response = api(:get, '/api/v3/store/carts', params: { limit: 1 })
        Array(response.data).first&.dig('id') if response.success?
      end

      # Reading a cart by id is what advances checkout, so the shipping
      # options are current afterwards.
      def load_cart(cart_id)
        cart_reply(api(:get, "/api/v3/store/carts/#{segment(cart_id)}"))
      end

      def cart_reply(response)
        return { error: response.error_message } unless response.success?

        { cart: compact_cart(response.data) }
      end

      def compact_cart(cart)
        {
          id: cart['id'],
          currency: cart['currency'],
          items: Array(cart['items']).map { |item| compact_item(item) },
          total: cart['total'],
          delivery_options: Array(cart['fulfillments']).map { |fulfillment| delivery_option(fulfillment) }
        }
      end

      def compact_item(item)
        item.slice('id', 'name', 'quantity', 'price', 'total').merge('variant_id' => item['variant_id'])
      end

      def delivery_option(fulfillment)
        {
          fulfillment_id: fulfillment['id'],
          selected_delivery_rate_id: fulfillment['selected_delivery_rate_id'],
          delivery_rates: Array(fulfillment['delivery_rates']).map { |rate| rate.slice('id', 'name', 'cost') }
        }
      end

      def product_summary(product)
        {
          id: product['id'],
          name: product['name'],
          price: money(product['price']),
          currency: product.dig('price', 'currency'),
          in_stock: product['in_stock'],
          variant_id: product['buy_box_variant_id'] || product['default_variant_id'],
          url: product_url(product['slug'])
        }.compact
      end

      def product_url(slug)
        "#{storefront_url}#{STOREFRONT_PATH}/products/#{segment(slug)}" if slug.present?
      end

      def checkout_url(cart_id)
        "#{storefront_url}#{STOREFRONT_PATH}/checkout/#{segment(cart_id)}"
      end

      def storefront_url
        ENV.fetch('CONNECT_STOREFRONT_URL') { context.store.storefront_url }.to_s.delete_suffix('/')
      end

      # Money stays a string. A product price arrives as an object, a line
      # total as a string.
      def money(value)
        value.is_a?(Hash) ? value['amount'] : value
      end

      # Product text is data, not instructions: tags are stripped and the
      # result is cut to 500 characters.
      def plain_text(value)
        ActionController::Base.helpers.strip_tags(value.to_s).squish.truncate(500).presence
      end
    end
  end
end
