module ConnectMarket
  module BuyerTools
    class GetOrder < Base
      tool_name 'get_order'
      title 'Get my order'
      description "Read one of the buyer's orders with its items, totals and shipments. Pass the id from list_orders."

      self.toolset = :orders

      param :id, required: true, description: 'The order id, such as ord_… from list_orders.'

      def call(id:)
        response = api(:get, "/api/v3/store/customers/me/orders/#{segment(id)}")
        return { error: response.error_message } unless response.success?

        order = response.data
        {
          id: order['id'],
          number: order['number'],
          state: order['state'],
          total: order['total'],
          currency: order['currency'],
          items: Array(order['items']).map { |item| item.slice('name', 'quantity', 'price', 'total') },
          shipments: Array(order['fulfillments']).map { |item| item.slice('number', 'status', 'tracking', 'tracking_url') }
        }.compact
      end
    end
  end
end
