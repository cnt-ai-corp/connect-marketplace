module ConnectMarket
  module Installments
    # The only place that carries the gateway's state to the marketplace. It
    # reads the operation once, then moves the session, the payment and the
    # order to match. Every step is safe to repeat.
    class Sync
      def self.call(session) = new(session).call

      # A state the gateway added later is not an error: it is still being
      # handled, so the reconciliation reads it again and the order waits.
      def self.known_state(state) = Client::STATES.include?(state) ? state : 'review'

      def initialize(session)
        @session = session
      end

      def call
        operation = @session.installment_operation
        return @session if operation.nil?

        # Read before the gateway is asked: a request this session made earlier
        # must be the one its outcome answers.
        requests = requested_records
        client = Client.current || raise(Client::Unavailable, 'Installments gateway is not described')
        remote = client.fetch(operation.operation_id)

        # The gateway answers again, so a refusal recorded earlier no longer applies.
        operation.update!(state: self.class.known_state(remote.state), last_checked_at: Time.current,
                          attention: operation.attention == 'gateway_refused' ? nil : operation.attention,
                          **DownPayment.attributes_for(remote))
        qr_data = DownPayment.apply(QrCode.apply(@session.external_data, remote), remote)
        @session.update!(external_data: qr_data) unless qr_data == @session.external_data
        @amount_mismatch = amount_mismatch?(remote)
        report_amount_mismatch(operation) if @amount_mismatch

        case operation.state
        when 'signed', 'review'
          # Only a pending session moves on: a completed one must not go back.
          @session.process if @session.can_process?
          if placed_another_way?
            close_unneeded(operation)
          else
            Hold.extend(@session, deadline: operation.waiting_for_down_payment? ? operation.down_payment_expires_at : nil,
                                  waiting: operation.waiting_for_down_payment?)
          end
        when 'completed' then place_order(operation)
        when 'declined'
          @session.fail if @session.can_fail?
          release_unless_placed
        when 'expired'
          @session.expire if @session.can_expire?
          release_unless_placed
        when 'canceled'
          cancel_session(operation)
          release_unless_placed
        when 'returned' then finish_return(requests)
        end

        settle_requests(requests, operation.state)
        @session
      end

      private

      def requested_records
        payments = Spree::Payment.where(payment_method_id: @session.payment_method_id, response_code: @session.external_id)
        # requested_action is computed from the capture events, not stored, so
        # it is read per payment rather than filtered in the query.
        {
          void: payments.where(status: 'requested').to_a.find { |payment| payment.requested_action == 'void' },
          refund: Spree::Refund.where(payment_id: payments.select(:id), status: 'requested').where.not(transaction_id: nil).first
        }
      end

      def settle_requests(requests, state)
        outcome = { 'canceled' => 'succeeded', 'expired' => 'succeeded', 'returned' => 'succeeded', 'completed' => 'failed' }[state]
        return if outcome.nil?

        requests.each do |kind, record|
          next if record.nil?

          Spree::Payments::HandleModificationWebhook.call(
            payment_method: @session.payment_method, action: :"#{kind}_#{outcome}", record: record, metadata: {}
          )
        end
      end

      def amount_mismatch?(remote)
        remote.amount_minor != minor(@session.amount) || remote.currency.to_s.upcase != @session.currency.to_s.upcase
      end

      def minor(amount)
        (amount.to_d * 100).round.to_i
      end

      def report_amount_mismatch(operation)
        operation.update!(attention: 'amount_mismatch')
        Rails.error.report(
          Client::Error.new('Installment amount or currency differs from the payment session'),
          handled: true, context: { payment_session_id: @session.id, operation_id: operation.operation_id },
          source: 'connect_market.installments.sync'
        )
      end

      # The order is placed only through the webhook workflow, which is the
      # single path that completes a payment. A failure to place it is kept
      # on the operation and holds the stock; it is not raised, so the job
      # does not retry the gateway call.
      def place_order(operation)
        return if @amount_mismatch

        @session.reload
        owner = @session.owner
        placed = owner.is_a?(Spree::Order) && owner.completed?
        return close_unneeded(operation) if placed_another_way?
        return if placed && @session.own_payment.present?

        begin
          Spree.payments_handle_webhook_workflow.call(
            payment_method: @session.payment_method, action: :authorized, payment_session: @session, metadata: {}
          )
        rescue StandardError => error
          Rails.error.report(error, handled: true, context: { payment_session_id: @session.id },
                                    source: 'connect_market.installments.sync')
        end

        @session.reload
        owner = @session.owner
        return if owner.is_a?(Spree::Order) && owner.completed?

        operation.update!(blocked_at: operation.blocked_at || Time.current)
        Hold.extend(@session)
      end

      # The contract was canceled after the buyer paid: a payment not yet taken
      # is voided, and a taken one is refunded without asking the gateway
      # again, since the operation is already canceled there. An order that
      # has shipped cannot be canceled here, so staff are told.
      def cancel_session(operation)
        @session.cancel if @session.can_cancel?
        payment = @session.own_payment
        if payment.present?
          if payment.completed?
            refund_paid(payment)
          elsif payment.status.in?(%w[checkout pending])
            payment.void!
          end
        end

        # An order paid another way does not depend on this contract, so it stays.
        return unless Spree::Payment.exists?(payment_method_id: @session.payment_method_id, response_code: @session.external_id)

        order = @session.owner
        return unless order.is_a?(Spree::Order) && order.completed? && !order.canceled?

        if order.shipped?
          operation.update!(attention: 'canceled_after_dispatch')
        else
          Spree.order_cancel_workflow.call(order: order)
        end
      end

      # The goods were returned at the gateway, maybe by another route. The
      # refund is made here unless one is already in progress. The order stays
      # completed: the goods had gone out.
      def finish_return(requests)
        return if requests[:refund].present?

        payment = @session.own_payment
        return if payment.nil?

        if payment.completed? && payment.credit_allowed.positive?
          Spree.refund_create_workflow.call(payment: payment, refunder: nil)
        elsif payment.status.in?(%w[checkout pending])
          payment.void!
        end
      end

      def refund_paid(payment)
        return if payment.credit_allowed.zero?

        Spree.refund_create_workflow.call(
          payment: payment,
          reason: Spree::RefundReason.order_canceled_reason(payment.owner.store),
          refunder: nil
        )
      end

      def release_unless_placed
        owner = @session.owner
        return if owner.is_a?(Spree::Order) && owner.completed?
        return if other_open_sessions?(owner)

        Spree::StockReservations::Release.call(owner: owner)
      end

      def other_open_sessions?(owner)
        owner.payment_sessions.where(payment_method_id: @session.payment_method_id, status: %w[pending processing])
             .where.not(id: @session.id).exists?
      end

      # The buyer placed the order with another method, so this contract is not needed.
      def placed_another_way?
        owner = @session.owner
        owner.is_a?(Spree::Order) && owner.completed? && @session.own_payment.nil?
      end

      # A contract is not canceled once the buyer says the first payment was handed
      # over: the money is with the seller, so staff settle it with both sides.
      def close_unneeded(operation)
        return Unwind.call(@session, reason: :paid_otherwise) unless down_payment_handed_over?(operation)

        operation.needs_staff!('paid_otherwise', source: 'connect_market.installments.sync')
      end

      def down_payment_handed_over?(operation)
        return true if operation.down_payment_state == 'received'

        operation.down_payment_state == 'awaiting' && operation.down_payment_claimed_at.present?
      end
    end
  end
end
