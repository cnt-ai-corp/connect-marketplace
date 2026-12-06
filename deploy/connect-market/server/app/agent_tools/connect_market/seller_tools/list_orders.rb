module ConnectMarket
  module SellerTools
    class ListOrders < Spree::AgentTool
      tool_name 'list_orders'
      title 'List orders'
      description "List this shop's orders, 25 per page. Each result has id, number, state and total (a string). " \
                  'Pass an id to get_order for the full order.'
      permission 'read_orders'
      audience :seller
      class_attribute :toolset, instance_accessor: false, default: :orders

      param :page, type: :integer, description: 'Page number, starting at 1.'

      def call(page: nil)
        response = ConnectMarket::SellerMcp::ApiDispatch.new(context).call(
          method: :get, path: '/api/v3/seller/orders', params: { limit: 25, page: [page.to_i, 1].max }
        )
        return { error: response.error_message } unless response.success?

        {
          orders: Array(response.data).map { |order| order.slice('id', 'number', 'state', 'total') },
          meta: response.meta
        }.compact
      end
    end
  end
end
