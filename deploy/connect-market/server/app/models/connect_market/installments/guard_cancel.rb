module ConnectMarket
  module Installments
    # Hook handler for `orders.cancel.before_cancel`. A contract the gateway
    # can no longer cancel means the buyer has signed it, so the order stays.
    class GuardCancel
      def call(workflow)
        order = workflow.order
        operation = Operation.where(operation_id: installment_codes(order)).order(:id).last
        return if operation.nil? || operation.state == 'canceled'

        remote = fetch(operation)
        return workflow.reject!(I18n.t('connect_market.installments.errors.cancel_unavailable')) if remote.nil?
        return if remote.state == 'canceled' || remote.cancelable

        workflow.reject!(I18n.t('connect_market.installments.errors.cancel_forbidden'))
      end

      private

      # The contract the buyer paid with: the codes of the valid installment payments.
      def installment_codes(order)
        order.payments.valid.joins(:payment_method).where(spree_payment_methods: { type: Gateway.name }).select(:response_code)
      end

      def fetch(operation)
        client = Client.current || raise(Client::Unavailable, 'Installments gateway is not described')
        client.fetch(operation.operation_id)
      rescue Client::Error
        nil
      end
    end
  end
end
