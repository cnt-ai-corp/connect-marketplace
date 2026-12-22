module ConnectMarket
  module Installments
    # Cancels a contract whose order cannot be placed. The buyer's payment is
    # voided or refunded by Sync, once the gateway has confirmed the cancel.
    class Unwind
      def self.call(session, reason:) = new(session, reason:).call

      def initialize(session, reason:)
        @session = session
        @reason = reason
      end

      def call
        operation = @session.installment_operation
        return :canceled if operation.nil?

        first_request = operation.cancel_requested_at.nil?
        if first_request
          operation.update!(cancel_requested_at: Time.current, attention: @reason.to_s)
        end

        outcome = cancel(operation)
        case outcome
        when :canceled
          # Only the first call reads the gateway again: a nested Sync can reach
          # this method once more, and that call must not loop back into Sync.
          # The state itself is written by Sync alone, from the gateway's answer.
          Sync.call(@session) if first_request
        when :refused then report_refusal(operation)
        end
        outcome
      end

      private

      def cancel(operation)
        client = Client.current || raise(Client::Unavailable, 'Installments gateway is not described')
        client.cancel(operation.operation_id, idempotency_key: "#{@session.prefixed_id}-unwind")
      rescue Client::Unavailable
        :pending
      rescue Client::Refused
        :refused
      end

      def report_refusal(operation)
        return if operation.attention == 'cancel_refused'

        operation.update!(attention: 'cancel_refused')
        Rails.error.report(
          Client::Error.new('Installment cancel was refused'), handled: true,
          context: { payment_session_id: @session.id, operation_id: operation.operation_id },
          source: 'connect_market.installments.unwind'
        )
      end
    end
  end
end
