module ConnectMarket
  module BuyerTools
    class ListOrders < Base
      tool_name 'list_orders'
      title 'List my orders'
      description "List the buyer's own orders, 25 per page. Each result has id, number, state and total. " \
                  'Pass an id to get_order for the details.'

      self.toolset = :orders

      param :page, type: :integer, description: 'Page number, starting at 1.'

      def call(page: nil)
        response = api(:get, '/api/v3/store/customers/me/orders', params: { limit: 25, page: [page.to_i, 1].max })
        return { error: response.error_message } unless response.success?

        {
          orders: Array(response.data).map { |order| order.slice('id', 'number', 'state', 'total', 'currency') },
          meta: response.meta
        }.compact
      end
    end
  end
end
