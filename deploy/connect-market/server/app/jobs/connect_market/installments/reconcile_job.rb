module ConnectMarket
  module Installments
    # Runs every minute and carries each contract that is still in progress to
    # its end: reads the gateway, places or unwinds the order, and repeats the
    # handover. A contract is claimed under a short lock before any network
    # call, so two runs never repeat the same work.
    class ReconcileJob < ApplicationJob
      queue_as :default

      BATCH = 50
      BLOCKED_FOR = 20.minutes
      SIGNED_FOR = 1.day
      PROBLEM_REPORTED_AFTER = 1.hour
      DRAFT_KEPT_FOR = 24.hours
      SETTLED_STATES = %w[declined expired canceled].freeze
      REPORTED_AT_ONCE = %w[paid_otherwise processing_too_long].freeze

      # A contract is due while the gateway can still change it, or while our
      # own side has steps left: an unplaced order, a cancel not yet confirmed,
      # a handover not yet confirmed, or a capture that failed recently.
      DUE_SQL = <<~SQL.squish.freeze
        (connect_installment_operations.state NOT IN ('declined', 'expired', 'canceled', 'completed', 'returned'))
        OR (connect_installment_operations.state = 'completed' AND NOT EXISTS (
          SELECT 1 FROM spree_payment_sessions ps JOIN spree_orders o ON o.id = ps.order_id
          WHERE ps.id = connect_installment_operations.payment_session_id AND o.completed_at IS NOT NULL))
        OR (connect_installment_operations.cancel_requested_at IS NOT NULL AND connect_installment_operations.state NOT IN ('canceled', 'returned'))
        OR (connect_installment_operations.handed_over_at IS NOT NULL AND connect_installment_operations.handover_confirmed_at IS NULL)
        OR (connect_installment_operations.handover_confirmed_at > ? AND connect_installment_operations.state NOT IN ('canceled', 'returned') AND NOT EXISTS (
          SELECT 1 FROM spree_payments p
          WHERE p.response_code = connect_installment_operations.operation_id AND p.status = 'completed'))
        OR EXISTS (
          SELECT 1 FROM spree_refunds r JOIN spree_payments rp ON rp.id = r.payment_id
          WHERE rp.response_code = connect_installment_operations.operation_id AND r.status = 'requested' AND r.transaction_id IS NOT NULL)
      SQL

      def perform
        return if Client.current.nil?

        due_operations.each { |operation| reconcile(operation) }
        remove_abandoned_drafts
      end

      private

      def due_operations
        Operation.where.not(payment_session_id: nil)
                 .where("(#{DUE_SQL})", SIGNED_FOR.ago)
                 .order(Arel.sql('connect_installment_operations.last_checked_at ASC NULLS FIRST'))
                 .limit(BATCH).to_a
      end

      def reconcile(operation)
        seen = operation.last_checked_at
        return unless claim(operation, seen)

        session = operation.payment_session
        Spree::Current.store = session.store
        Sync.call(session)
        operation.reload

        owner = session.owner
        placed = owner.is_a?(Spree::Order) && owner.completed?
        if placed
          Handover.call(owner) if operation.handed_over_at
        else
          unwind_if_stale(operation, session, owner)
        end
        flag_problems(operation, seen)
      rescue Client::Unavailable
        # The gateway is down: the next run asks again, and nothing is reported.
        nil
      rescue Client::Refused
        operation.reload.gateway_refused!(source: 'connect_market.installments.reconcile')
      rescue StandardError => error
        Rails.error.report(error, handled: true, context: { operation_id: operation.operation_id },
                                  source: 'connect_market.installments.reconcile')
      end

      # Marks the contract as checked before the gateway is asked, so a
      # failing gateway cannot keep the same 50 contracts at the front forever.
      def claim(operation, seen)
        claimed = false
        operation.with_lock do
          if operation.last_checked_at == seen
            operation.update!(last_checked_at: Time.current)
            claimed = true
          end
        end
        claimed
      end

      def unwind_if_stale(operation, session, owner)
        if operation.cancel_requested_at && operation.state != 'canceled'
          return if operation.attention == 'cancel_refused'

          Unwind.call(session, reason: :retry)
        # The buyer may already have paid the seller the down payment, so a changed cart is not undone then.
        elsif blocked_too_long?(operation) ||
              (owner && !operation.down_payment_in_progress? && Fingerprint.for(owner) != operation.fingerprint)
          Unwind.call(session, reason: blocked_too_long?(operation) ? :blocked : :changed)
        end
      end

      def blocked_too_long?(operation)
        operation.blocked_at.present? && operation.blocked_at < BLOCKED_FOR.ago
      end

      def flag_problems(operation, seen)
        # A down payment may be due days after signing, so its own deadline is the start.
        signed_since = (operation.waiting_for_down_payment? && operation.down_payment_expires_at) || operation.created_at
        if operation.state == 'signed' && signed_since < SIGNED_FOR.ago
          operation.needs_staff!('processing_too_long', source: 'connect_market.installments.reconcile')
        end
        report_old_problem(operation, seen)
      end

      # Reported once: in the run where the hour mark of the problem's start falls
      # between the previous check and this one.
      def report_old_problem(operation, seen)
        return if operation.attention.nil?
        # Staff heard about these when they were marked; a cancel that hangs is a new problem.
        return if REPORTED_AT_ONCE.include?(operation.attention) && operation.cancel_requested_at.nil?

        started = [operation.blocked_at, operation.cancel_requested_at, operation.handed_over_at].compact.min
        started ||= operation.created_at
        mark = started + PROBLEM_REPORTED_AFTER
        return if mark > Time.current
        return unless seen.nil? || seen < mark

        Rails.error.report(
          Client::Error.new("Installment needs attention: #{operation.attention}"), handled: true,
          context: { operation_id: operation.operation_id }, source: 'connect_market.installments.reconcile'
        )
      end

      # A draft from a seller's site that was never placed is removed a day after
      # its contract was declined, expired or canceled. The contract and the
      # site request stay, so the buyer still sees the status.
      def remove_abandoned_drafts
        Operation.where(id: SiteRequest.select(:connect_installment_operation_id))
                 .where(state: SETTLED_STATES, updated_at: ..DRAFT_KEPT_FOR.ago)
                 .where(payment_session_id: Spree::PaymentSession.joins(:order)
                   .where(spree_orders: { completed_at: nil, cart_id: nil }).select(:id))
                 .limit(BATCH).each do |operation|
          remove_draft(operation)
        rescue StandardError => error
          Rails.error.report(error, handled: true, context: { operation_id: operation.operation_id },
                                    source: 'connect_market.installments.reconcile')
        end
      end

      def remove_draft(operation)
        return unless SiteRequest.exists?(connect_installment_operation_id: operation.id)

        order = operation.payment_session&.order
        return if order.nil? || order.completed_at.present? || order.cart_id.present?

        other_open = Operation.where(payment_session_id: order.payment_sessions.select(:id))
                              .where.not(state: SETTLED_STATES).exists?
        return if other_open

        Spree::Order.transaction do
          order.payment_sessions.each(&:destroy!)
          order.destroy!
        end
      end
    end
  end
end
