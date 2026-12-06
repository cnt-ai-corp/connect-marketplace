module ConnectMarket
  module BuyerTools
    class AddToCart < Base
      tool_name 'add_to_cart'
      title 'Add to cart'
      description "Add a variant to the buyer's cart, creating the cart if there is none. Use the variant_id from " \
                  'search_products or get_product. Returns the cart.'

      self.toolset = :cart
      mutating!
      additive!

      param :variant_id, required: true, description: 'The variant id, from search_products or get_product.'
      param :quantity, type: :integer, description: 'How many to add. Defaults to 1.'

      def call(variant_id:, quantity: nil)
        cart_id = current_cart_id || create_cart
        return { error: NO_CART } if cart_id.nil?

        cart_reply(api(:post, "/api/v3/store/carts/#{segment(cart_id)}/items",
                       body: { variant_id: variant_id.to_s, quantity: [quantity.to_i, 1].max }))
      end

      private

      def create_cart
        response = api(:post, '/api/v3/store/carts', body: { currency: context.store.default_currency })
        response.data['id'] if response.success?
      end
    end
  end
end
