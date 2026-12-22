module ConnectMarket
  module SellerTools
    class ListOrders < Spree::AgentTool
      tool_name 'list_orders'
      title 'List orders'
      description "List this shop's orders, 25 per page. Each result has id, number, status, payment_status, " \
                  'fulfillment_status, customer_note, total (a string) and completed_at (when the order was placed). ' \
                  'An order from the seller\'s own website has the code from the chat message in customer_note. ' \
                  'Pass an id to get_order for the full order.'
      permission 'read_orders'
      audience :seller
      class_attribute :toolset, instance_accessor: false, default: :orders
      ORDER_FIELDS = %w[id number status payment_status fulfillment_status customer_note total completed_at].freeze

      param :page, type: :integer, description: 'Page number, starting at 1.'

      def call(page: nil)
        response = ConnectMarket::SellerMcp::ApiDispatch.new(context).call(
          method: :get, path: '/api/v3/seller/orders', params: { limit: 25, page: [page.to_i, 1].max }
        )
        return { error: response.error_message } unless response.success?

        {
          orders: Array(response.data).map { |order| order.slice(*ORDER_FIELDS) },
          meta: response.meta
        }.compact
      end
    end
  end
end
