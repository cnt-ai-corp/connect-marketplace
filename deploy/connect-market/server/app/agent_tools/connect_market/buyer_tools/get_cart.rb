module ConnectMarket
  module BuyerTools
    class GetCart < Base
      tool_name 'get_cart'
      title 'Get the cart'
      description "Read the buyer's current cart: its items, totals and the delivery options with their rate ids. " \
                  'Use it before set_delivery.'

      self.toolset = :cart

      def call
        cart_id = current_cart_id
        return { cart: nil, note: 'The buyer has no cart yet.' } if cart_id.nil?

        load_cart(cart_id)
      end
    end
  end
end
