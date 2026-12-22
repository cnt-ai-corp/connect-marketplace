module ConnectMarket
  module SellerTools
    class GetProduct < Spree::AgentTool
      tool_name 'get_product'
      title 'Get a product'
      description "Read one of this shop's products in full, with its variants, prices, stock and media. " \
                  'Pass the prefixed id from list_products.'
      permission 'read_products'
      audience :seller
      class_attribute :toolset, instance_accessor: false, default: :catalog

      param :id, required: true, description: 'The product id, such as prod_… from list_products.'

      def call(id:)
        response = ConnectMarket::SellerMcp::ApiDispatch.new(context).call(
          method: :get, path: "/api/v3/seller/products/#{ERB::Util.url_encode(id.to_s)}",
          params: { expand: 'variants.prices,variants.stock_levels,media' }
        )
        return { error: response.error_message } unless response.success?

        response.data
      end
    end
  end
end
