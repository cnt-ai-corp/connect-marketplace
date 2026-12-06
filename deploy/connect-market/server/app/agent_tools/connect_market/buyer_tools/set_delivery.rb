module ConnectMarket
  module BuyerTools
    class SetDelivery < Base
      tool_name 'set_delivery'
      title 'Set the delivery address and method'
      description "Set where the buyer's cart ships and, optionally, the delivery method. Give a saved address_id or " \
                  'a new address. Then pass a delivery_rate_id from the cart\'s delivery_options.'

      self.toolset = :cart
      mutating!
      additive!

      param :address_id, description: 'A saved address id from list_addresses.'
      param :address, type: :object,
                      description: 'A new address: first_name, last_name, address1, city, postal_code, country_code, ' \
                                   'and state_code where the country has states.'
      param :delivery_rate_id, description: 'A rate id from the cart\'s delivery_options.'

      def call(address_id: nil, address: nil, delivery_rate_id: nil)
        cart_id = current_cart_id
        return { error: NO_CART } if cart_id.nil?

        if address_id.present? || address.present?
          address_body = address_id.present? ? { shipping_address_id: address_id.to_s } : { shipping_address: address_fields(address) }
          response = api(:patch, "/api/v3/store/carts/#{segment(cart_id)}", body: address_body.merge(use_shipping: true))
          return { error: response.error_message } unless response.success?
        end

        return load_cart(cart_id) if delivery_rate_id.blank?

        choose_rate(cart_id, delivery_rate_id.to_s)
      end

      private

      def address_fields(address)
        return {} unless address.is_a?(Hash)

        address.stringify_keys.slice(*ADDRESS_FIELDS)
      end

      # The rate belongs to one fulfillment of the cart, and the Store API
      # selects it there. Reading the cart first gives the rates that exist
      # now, after the address was set.
      def choose_rate(cart_id, rate_id)
        cart = load_cart_data(cart_id)
        fulfillment = Array(cart['fulfillments']).find do |item|
          Array(item['delivery_rates']).any? { |rate| rate['id'] == rate_id }
        end
        return { error: 'That delivery method is not offered for this cart. Check delivery_options in get_cart.' } if fulfillment.nil?

        cart_reply(api(:patch, "/api/v3/store/carts/#{segment(cart_id)}/fulfillments/#{segment(fulfillment['id'])}",
                       body: { selected_delivery_rate_id: rate_id }))
      end

      def load_cart_data(cart_id)
        response = api(:get, "/api/v3/store/carts/#{segment(cart_id)}")
        response.success? ? response.data : {}
      end
    end
  end
end
