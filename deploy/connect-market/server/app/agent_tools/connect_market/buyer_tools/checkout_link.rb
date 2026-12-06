module ConnectMarket
  module BuyerTools
    class CheckoutLink < Base
      tool_name 'checkout_link'
      title 'Get the checkout link'
      description "Get the link to the page where the buyer reviews and pays for the cart. The buyer pays there, not here. " \
                  'Give the link to the buyer.'

      self.toolset = :cart

      # Makes no checkout call. It reads the cart's id from the buyer's cart list only.
      def call
        cart_id = current_cart_id
        return { error: NO_CART } if cart_id.nil?

        { url: checkout_url(cart_id), note: 'The buyer pays on this page.' }
      end
    end
  end
end
