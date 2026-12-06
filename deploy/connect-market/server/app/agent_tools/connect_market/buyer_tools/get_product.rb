module ConnectMarket
  module BuyerTools
    class GetProduct < Base
      tool_name 'get_product'
      title 'Get a product'
      description 'Read one product with its description, price and variants. Pass its id or slug from ' \
                  'search_products. Pass a variant id from variants to add_to_cart.'

      param :id, required: true, description: 'The product id or slug.'

      def call(id:)
        response = api(:get, "/api/v3/store/products/#{segment(id)}", params: { expand: 'variants' })
        return { error: response.error_message } unless response.success?

        product = response.data
        product_summary(product).merge(
          description: plain_text(product['description']),
          variants: Array(product['variants']).map do |variant|
            { id: variant['id'], options: variant['options_text'], price: money(variant['price']),
              in_stock: variant['in_stock'] }.compact
          end
        ).compact
      end
    end
  end
end
