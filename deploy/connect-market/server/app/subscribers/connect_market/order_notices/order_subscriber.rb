module ConnectMarket
  module OrderNotices
    # order.placed can be lost or repeated; DeliverJob and CatchUpJob settle that.
    class OrderSubscriber < Spree::Subscriber
      subscribes_to 'order.placed'

      def handle(event)
        return unless OrderNotices.enabled?

        order = Spree::Order.find_by_prefix_id(event.payload['id'])
        return if order.nil?

        Chat.active.where(store_id: order.store_id).find_each do |chat|
          DeliverJob.perform_later(order.id, chat.id)
        end
      end
    end
  end
end
