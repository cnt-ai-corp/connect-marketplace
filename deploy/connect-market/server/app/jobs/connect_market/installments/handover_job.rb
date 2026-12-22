module ConnectMarket
  module Installments
    # Runs Handover for one order, off the request that shipped it. A gateway
    # outage is not retried here: ReconcileJob repeats the notice.
    class HandoverJob < ApplicationJob
      queue_as :default

      discard_on ActiveRecord::RecordNotFound

      def perform(order_id)
        order = Spree::Order.find(order_id)
        Spree::Current.store = order.store
        Handover.call(order)
      end
    end
  end
end
