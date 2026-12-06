module ConnectMarket
  module BuyerTools
    class RemoveCartItem < Base
      tool_name 'remove_cart_item'
      title 'Remove a cart item'
      description "Remove one item from the buyer's cart. Pass the item id from get_cart. Returns the cart without it."

      self.toolset = :cart
      mutating!

      param :item_id, required: true, description: 'The cart item id from get_cart.'

      def call(item_id:)
        cart_id = current_cart_id
        return { error: NO_CART } if cart_id.nil?

        response = api(:delete, "/api/v3/store/carts/#{segment(cart_id)}/items/#{segment(item_id)}")
        return { error: response.error_message } unless response.success?

        load_cart(cart_id)
      end
    end
  end
end
