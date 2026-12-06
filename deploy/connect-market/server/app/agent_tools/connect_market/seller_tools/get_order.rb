module ConnectMarket
  module SellerTools
    class GetOrder < Spree::AgentTool
      tool_name 'get_order'
      title 'Get an order'
      description "Read one of this shop's orders in full, with its items and shipments. Pass the prefixed id " \
                  'from list_orders.'
      permission 'read_orders'
      audience :seller
      class_attribute :toolset, instance_accessor: false, default: :orders

      param :id, required: true, description: 'The order id, such as ord_… from list_orders.'

      def call(id:)
        response = ConnectMarket::SellerMcp::ApiDispatch.new(context).call(
          method: :get, path: "/api/v3/seller/orders/#{ERB::Util.url_encode(id.to_s)}"
        )
        return { error: response.error_message } unless response.success?

        response.data
      end
    end
  end
end
