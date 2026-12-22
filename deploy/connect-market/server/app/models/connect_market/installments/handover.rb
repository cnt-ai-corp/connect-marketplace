module ConnectMarket
  module Installments
    # Tells the gateway that the goods of an installment order have gone out,
    # then takes the buyer's payment. A repeat sends no second notice: once the
    # gateway has accepted, only a payment not yet taken is captured.
    class Handover
      def self.call(order) = new(order).call

      def initialize(order)
        @order = order
      end

      def call
        codes = @order.payments.valid.joins(:payment_method).where(spree_payment_methods: { type: Gateway.name }).select(:response_code)
        operation = Operation.where(operation_id: codes).order(:id).last
        return if operation.nil?

        operation.update!(handed_over_at: operation.handed_over_at || Time.current)
        if operation.handover_confirmed_at.nil?
          outcome = notify(operation)
          return outcome unless outcome == :accepted

          # Saved before the capture: the gateway refuses a capture until it can see this.
          operation.update!(handover_confirmed_at: Time.current)
        end
        capture(operation)
        :accepted
      end

      private

      def notify(operation)
        client = Client.current || raise(Client::Unavailable, 'Installments gateway is not described')
        key = "#{operation.payment_session.prefixed_id}-handover"
        outcome = client.fulfill(operation.operation_id, idempotency_key: key)
        operation.update!(attention: 'handover_refused') if outcome == :refused
        outcome
      rescue Client::Unavailable
        :pending
      rescue Client::Refused
        operation.update!(attention: "handover_refused")
        :refused
      end

      def capture(operation)
        payment = operation.payment_session&.own_payment
        return unless payment&.status.in?(Spree::Payment::CAPTURABLE_STATUSES)

        result = Spree.payment_capture_workflow.call(payment: payment)
        return if result.success?

        Rails.error.report(
          Client::Error.new("Installment capture failed: #{result.error}"), handled: true,
          context: { payment_id: payment.id, operation_id: operation.operation_id },
          source: 'connect_market.installments.handover'
        )
      end
    end
  end
end
