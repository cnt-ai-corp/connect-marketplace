module ConnectMarket
  module Installments
    # Hands an installment order over to the gateway after a parcel has gone out.
    # Every parcel publishes the event; HandoverJob sends the notice only once.
    class DispatchSubscriber < Spree::Subscriber
      subscribes_to 'fulfillment.fulfilled'

      def handle(event)
        fulfillment = Spree::Fulfillment.find_by_prefix_id(event.payload['id'])
        order = fulfillment&.order
        return if order.nil?
        codes = order.payments.valid.joins(:payment_method).where(spree_payment_methods: { type: Gateway.name }).select(:response_code)
        return unless Operation.where(operation_id: codes).exists?

        HandoverJob.perform_later(order.id)
      end
    end
  end
end
