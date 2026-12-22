module ConnectMarket
  module Installments
    # Hook handler for `refunds.create.validate`. An installment payment can be
    # refunded only whole, and not once the goods have gone out. A contract the
    # gateway has already canceled is refunded by Sync, so it passes here.
    class GuardRefund
      def call(workflow)
        payment = workflow.payment
        return unless payment.payment_method.is_a?(Gateway)

        operation = Operation.find_by(operation_id: payment.response_code)
        return if operation.nil? || operation.state == 'canceled'

        amount = workflow.amount || payment.credit_allowed
        if operation.handed_over_at
          workflow.reject!(I18n.t('connect_market.installments.errors.refund_after_dispatch'))
        elsif amount.to_d < payment.amount.to_d
          workflow.reject!(I18n.t('connect_market.installments.errors.whole_only'))
        end
      end
    end
  end
end
