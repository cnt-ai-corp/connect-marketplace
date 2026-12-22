module ConnectMarket
  module Installments
    # Hook handler for `refunds.create.validate`. An installment payment can be
    # refunded only whole, and only once the gateway has confirmed the handover.
    # A contract the gateway has already canceled or returned is refunded by
    # Sync, so it passes here.
    class GuardRefund
      def call(workflow)
        payment = workflow.payment
        return unless payment.payment_method.is_a?(Gateway)

        operation = Operation.find_by(operation_id: payment.response_code)
        return if operation.nil? || operation.state.in?(%w[canceled returned])

        amount = workflow.amount || payment.credit_allowed
        if operation.handed_over_at && operation.handover_confirmed_at.nil?
          workflow.reject!(I18n.t('connect_market.installments.errors.return_not_ready'))
        elsif amount.to_d < payment.amount.to_d
          workflow.reject!(I18n.t('connect_market.installments.errors.whole_only'))
        end
      end
    end
  end
end
