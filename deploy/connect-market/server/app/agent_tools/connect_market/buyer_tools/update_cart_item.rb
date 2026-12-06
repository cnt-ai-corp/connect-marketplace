module ConnectMarket
  module BuyerTools
    class UpdateCartItem < Base
      tool_name 'update_cart_item'
      title 'Change a cart item'
      description "Change the quantity of an item in the buyer's cart. Pass the item id from get_cart. " \
                  'To remove an item, use remove_cart_item.'

      self.toolset = :cart
      mutating!

      param :item_id, required: true, description: 'The cart item id from get_cart.'
      param :quantity, type: :integer, required: true, description: 'The new quantity, at least 1.'

      def call(item_id:, quantity:)
        cart_id = current_cart_id
        return { error: NO_CART } if cart_id.nil?

        cart_reply(api(:patch, "/api/v3/store/carts/#{segment(cart_id)}/items/#{segment(item_id)}",
                       body: { quantity: quantity.to_i }))
      end
    end
  end
end
