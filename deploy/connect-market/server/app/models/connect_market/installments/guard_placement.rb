module ConnectMarket
  module Installments
    # Hook handler for `carts.complete.validate` and `orders.complete.validate`.
    # An order paid by installments is placed only while its contract still
    # matches the goods and the stock. Orders without a contract are not touched.
    class GuardPlacement
      def call(workflow)
        owner = workflow.respond_to?(:cart) ? workflow.cart : workflow.order
        operation = Operation.where(payment_session_id: owner.payment_sessions.select(:id)).order(:id).last
        return if operation.nil?
        return unless contract_in_use?(owner, operation)

        if operation.cancel_requested_at && operation.state != 'canceled' && operation.attention != 'cancel_refused'
          return workflow.reject!(I18n.t('connect_market.installments.errors.cancel_pending'))
        end
        return workflow.reject!(I18n.t('connect_market.installments.errors.contract_signed')) if signed_and_unpaid?(operation)
        return workflow.reject!(I18n.t('connect_market.installments.errors.changed')) if Fingerprint.for(owner) != operation.fingerprint
        return unless owner.is_a?(Spree::Order) && short_of_stock?(owner)

        workflow.reject!(I18n.t('connect_market.installments.errors.out_of_stock'))
      end

      private

      # The buyer signed, and may already have handed the first payment over. Only
      # the contract itself may place this order, and then its payment exists.
      def signed_and_unpaid?(operation)
        operation.state.in?(%w[signed review]) && operation.payment_session&.own_payment.nil?
      end

      def contract_in_use?(owner, operation)
        return true if operation.payment_session&.status.in?(%w[processing completed])

        owner.payments.valid.includes(:payment_method).any? { |payment| payment.payment_method.is_a?(Gateway) }
      end

      # A variant may appear on several lines: its lines are counted together.
      def short_of_stock?(order)
        order.line_items.group_by(&:variant).any? do |variant, lines|
          !Spree::Stock::Quantifier.new(variant, excluded_order: order).can_supply?(lines.sum(&:quantity))
        end
      end
    end
  end
end
