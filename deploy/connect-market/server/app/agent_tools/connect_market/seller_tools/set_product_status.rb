module ConnectMarket
  module SellerTools
    class SetProductStatus < Spree::AgentTool
      # Status is not a field a seller writes. Each choice is a member action
      # on the Seller API, and `active` only asks the marketplace to publish.
      ACTIONS = { 'active' => 'submit', 'draft' => 'draft', 'archived' => 'archive' }.freeze

      tool_name 'set_product_status'
      title 'Set product status'
      description 'Change a product status. active puts it on sale: on this shop\'s own site at once, and on the ' \
                  'marketplace only once staff approve it. draft takes it off sale. archived archives it. ' \
                  'Use place_product to choose the sites it is shown on.'
      permission 'write_products'
      mutating!
      audience :seller
      class_attribute :toolset, instance_accessor: false, default: :catalog

      param :id, required: true, description: 'The product id, such as prod_… from list_products.'
      param :status, required: true, description: 'One of active, draft or archived.'

      def call(id:, status:)
        action = ACTIONS[status.to_s]
        return { error: 'Status must be active, draft or archived.' } if action.nil?

        response = ConnectMarket::SellerMcp::ApiDispatch.new(context).call(
          method: :patch, path: "/api/v3/seller/products/#{ERB::Util.url_encode(id.to_s)}/#{action}"
        )
        return { error: response.error_message } unless response.success?

        response.data
      end

      def summary(arguments)
        "Set product #{arguments[:id]} to #{arguments[:status]}"
      end
    end
  end
end
