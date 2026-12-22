module ConnectMarket
  module Installments
    # Hook handler for `fulfillments.fulfill.validate`. Until the gateway has
    # handed the contract over, it may still cancel it, so the goods wait.
    class GuardDispatch
      def call(workflow)
        order = workflow.fulfillment.order
        return if order.nil?

        codes = order.payments.valid.joins(:payment_method).where(spree_payment_methods: { type: Gateway.name }).select(:response_code)
        operation = Operation.where(operation_id: codes).order(:id).last
        return if operation.nil? || operation.handed_over_at

        remote = fetch(operation)
        return workflow.reject!(I18n.t('connect_market.installments.errors.check_unavailable')) if remote.nil?
        return if remote.state == 'completed'

        workflow.reject!(I18n.t('connect_market.installments.errors.not_completed'))
      end

      private

      def fetch(operation)
        client = Client.current || raise(Client::Unavailable, 'Installments gateway is not described')
        client.fetch(operation.operation_id)
      rescue Client::Error
        nil
      end
    end
  end
end
