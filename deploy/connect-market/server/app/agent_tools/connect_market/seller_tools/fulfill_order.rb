module ConnectMarket
  module SellerTools
    class FulfillOrder < Spree::AgentTool
      tool_name 'fulfill_order'
      title 'Mark a shipment as sent'
      description 'Mark one shipment (fulfillment) of an order as sent, with an optional tracking number. The buyer ' \
                  'gets the dispatch email. Get both ids from get_order.'
      permission 'write_fulfillments'
      mutating!
      audience :seller
      class_attribute :toolset, instance_accessor: false, default: :orders

      param :order_id, required: true, description: 'The order id, such as ord_….'
      param :fulfillment_id, required: true, description: 'The shipment id from get_order.'
      param :tracking, description: 'Carrier tracking number.'

      def call(order_id:, fulfillment_id:, tracking: nil)
        path = "/api/v3/seller/orders/#{ERB::Util.url_encode(order_id.to_s)}" \
               "/fulfillments/#{ERB::Util.url_encode(fulfillment_id.to_s)}/fulfill"
        body = tracking.present? ? { tracking: tracking.to_s } : nil

        response = ConnectMarket::SellerMcp::ApiDispatch.new(context).call(method: :patch, path: path, body: body)
        return { error: response.error_message } unless response.success?

        response.data
      end

      def summary(arguments)
        "Mark shipment #{arguments[:fulfillment_id]} of order #{arguments[:order_id]} as sent"
      end
    end
  end
end
