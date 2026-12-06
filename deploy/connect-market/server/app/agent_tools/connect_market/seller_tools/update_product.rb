module ConnectMarket
  module SellerTools
    class UpdateProduct < Spree::AgentTool
      tool_name 'update_product'
      title 'Update a product'
      description "Change fields of one of this shop's products, such as its name or description. Pass its id and " \
                  'an attributes object with only the fields to change. Use set_product_status for its status.'
      permission 'write_products'
      mutating!
      audience :seller
      class_attribute :toolset, instance_accessor: false, default: :catalog

      param :id, required: true, description: 'The product id, such as prod_… from list_products.'
      param :attributes, type: :object, required: true,
                         description: 'The fields to change, as a JSON object, such as {"name": "Hand-thrown mug"}.'

      def call(id:, attributes:)
        return { error: 'Give at least one field to change in attributes.' } unless attributes.is_a?(Hash) && attributes.any?

        response = ConnectMarket::SellerMcp::ApiDispatch.new(context).call(
          method: :patch, path: "/api/v3/seller/products/#{ERB::Util.url_encode(id.to_s)}", body: attributes
        )
        return { error: response.error_message } unless response.success?

        { product: response.data.slice('id', 'name', 'status', 'price') }
      end

      def summary(arguments)
        "Update product #{arguments[:id]}"
      end
    end
  end
end
