module ConnectMarket
  module Installments
    # The "Рассрочка" payment method. Nothing here reads the gateway's state
    # except through Sync, and the local answers below follow the state Sync
    # last wrote, so a canceled contract never reaches the gateway twice.
    class Gateway < Spree::Gateway
      self.accepts_money_amounts = true

      SESSION_TTL = 30.minutes
      OPEN_STATUSES = %w[pending processing].freeze

      def self.api_type = 'installments'

      def default_name = 'Рассрочка'

      def provider_class = self.class

      def session_required? = true

      def source_required? = false

      def payment_profiles_supported? = false

      def payment_session_class = Session

      def payment_source_class = nil

      def paid_to_seller? = true

      # A contract the buyer already signed stays payable even if the seller's
      # account or the category changed since: the payment is created only
      # after the signature, and an order without it would be left unpaid.
      # Opening a new contract still goes through Availability alone.
      def available_for_order?(purchase)
        super && (signed_contract?(purchase) || Availability.call(purchase).ok?)
      end

      # The amount is always the order's total: a figure sent by the client is
      # ignored, and so is external_data, since the gateway owns the request.
      def create_payment_session(order:, amount: nil, external_data: {})
        availability = Availability.call(order)
        raise Spree::Core::GatewayError, message('unavailable') unless availability.ok?

        fingerprint = Fingerprint.for(order)
        # The gateway may have moved on since the last reading: a buyer who
        # signed, or the gateway that completed the contract, must be seen
        # before any old contract is canceled.
        open_payment_sessions(order).each { |session| synchronize(session) }
        # Read again: a placement made by Sync is not visible on this object.
        raise Spree::Core::GatewayError, message('already_placed') if order.reload.completed?

        open_sessions = open_payment_sessions(order)
        program = requested_program(external_data)
        reusable = open_sessions.find { |session| reusable?(session, fingerprint) }
        if reusable && keeps_program?(reusable, program)
          (open_sessions - [reusable]).each { |session| retire(session) }
          return reusable
        end

        # The program is checked before anything is canceled, so a wrong choice
        # never costs the buyer a contract that is already open.
        program = offered_program(order, availability.account, program)
        open_sessions.each { |session| retire(session) }

        request = RequestBuilder.call(order, account: availability.account, return_url: return_url_for(order), program:)
        session = payment_session_class.create!(
          owner: order, payment_method: self, amount: order.total, currency: order.currency,
          status: 'pending', external_id: "new-#{SecureRandom.uuid}", customer: order.customer,
          expires_at: SESSION_TTL.from_now, external_data: {}
        )

        unless Hold.extend(session)
          session.cancel
          raise Spree::Core::GatewayError, message('out_of_stock')
        end

        begin
          remote = client!.create(request, idempotency_key: "#{session.prefixed_id}-create")
        rescue Client::Error
          session.fail
          raise Spree::Core::GatewayError, message('unavailable')
        end

        external_data = QrCode.apply({ 'redirect_url' => remote.url }, remote)
        # The gateway answers with a contract we already hold when the purchase
        # number is reused. The contract moves to this session; the earlier
        # session gives up the shared external id, so both can exist.
        earlier = Operation.find_by(operation_id: remote.id)&.payment_session
        if earlier&.completed?
          session.cancel
          raise Spree::Core::GatewayError, message('already_placed')
        end

        Operation.transaction do
          if earlier
            earlier.fail if earlier.can_fail?
            earlier.update!(external_id: "replaced-#{earlier.prefixed_id}")
          end
          session.update!(external_id: remote.id, external_data:)
          operation = Operation.find_or_initialize_by(operation_id: remote.id)
          operation.update!(payment_session: session, seller: operation.seller || availability.seller,
                            fingerprint: fingerprint, state: Sync.known_state(remote.state), program: program)
        end
        session
      end

      # The contract changes only when the buyer's goods or sum change, and
      # then the storefront must open a new session.
      def update_payment_session(payment_session:, amount: nil, external_data: {})
        amount_changed = amount.present? && BigDecimal(amount.to_s) != payment_session.amount
        operation = payment_session.installment_operation
        program = requested_program(external_data)
        program_changed = operation && program.present? && program != operation.program
        return unless amount_changed || program_changed || (operation && Fingerprint.for(payment_session.owner) != operation.fingerprint)

        raise Spree::Core::GatewayError, message('changed')
      end

      def complete_payment_session(payment_session:, params: {})
        Sync.call(payment_session)
        payment_session
      rescue Client::Unavailable, Client::Refused
        raise Spree::Core::GatewayError, message('unavailable')
      end

      def cancel_payment_session(payment_session:)
        operation = payment_session.installment_operation
        return payment_session.cancel if operation.nil?

        case remote_cancel(operation, "#{payment_session.prefixed_id}-cancel")
        when :canceled
          operation.update!(state: 'canceled')
          payment_session.cancel
        when :refused then raise Spree::Core::GatewayError, message('refused')
        else raise Spree::Core::GatewayError, message('unavailable')
        end
      end

      # The authorization is the operation id, which keys the payment to its
      # session.
      def capture(_money, response_code, _gateway_options = {})
        success(response_code)
      end

      def authorize(_money, _payment_source, gateway_options = {})
        confirmed(gateway_options)
      end

      def purchase(_money, _payment_source, gateway_options = {})
        confirmed(gateway_options)
      end

      def void(response_code, options = {})
        operation = operation_for(response_code)
        return success(response_code) if operation.nil? || %w[canceled returned].include?(operation.state)

        key = "#{options[:idempotency_key].presence || operation.operation_id}-void"
        apply_cancel(operation, remote_cancel(operation, key), response_code)
      end

      def credit(money, response_code, options = {})
        operation = operation_for(response_code)
        raise Spree::Core::GatewayError, message('not_found') if operation.nil?
        raise Spree::Core::GatewayError, message('whole_only') unless money.to_d == operation.payment_session.amount.to_d

        refund_key = refund_key(options)
        return success(refund_key) if %w[canceled returned].include?(operation.state)
        return return_goods(operation, refund_key) if operation.handover_confirmed_at
        # The goods may be on their way: the return is asked only once the gateway has confirmed the handover.
        raise Spree::Core::GatewayError, message('return_not_ready') if operation.handed_over_at

        apply_cancel(operation, remote_cancel(operation, refund_key), refund_key)
      end

      def cancel(response_code, payment = nil, refund: true)
        return void(response_code) unless payment&.completed?
        return success(response_code) unless refund
        return success(response_code) if payment.credit_allowed.zero?

        result = Spree.refund_create_workflow.call(
          payment: payment,
          reason: Spree::RefundReason.order_canceled_reason(payment.owner.store),
          refunder: payment.order&.canceler
        )
        raise Spree::Core::GatewayError, result.error.value.to_s if result.failure?

        success(response_code, requested: result.value.requested?)
      end

      def can_void?(payment)
        !payment.completed?
      end

      def can_capture?(payment)
        operation = operation_for(payment.response_code)
        payment.status.in?(%w[checkout pending]) && operation.present? && operation.handover_confirmed_at.present?
      end

      def parse_webhook_event(raw_body, headers)
        client = Client.current
        raise Spree::PaymentMethod::WebhookSignatureError, 'Installments gateway is not described' if client.nil?

        event = verify_event(client, raw_body, headers)
        session = operation_for(event.operation_id)&.payment_session
        return nil unless session&.payment_method_id == id

        SyncJob.perform_later(session.id)
        nil
      end

      private

      def client!
        Client.current || raise(Client::Unavailable, 'Installments gateway is not described')
      end

      def verify_event(client, raw_body, headers)
        client.verify_event(raw_body, headers)
      rescue Client::SignatureError => error
        raise Spree::PaymentMethod::WebhookSignatureError, error.message
      end

      def operation_for(response_code)
        return nil if response_code.blank?

        Operation.find_by(operation_id: response_code)
      end

      def signed_contract?(purchase)
        fingerprint = Fingerprint.for(purchase)
        purchase.payment_sessions.where(payment_method: self).includes(:installment_operation).any? do |session|
          operation = session.installment_operation
          operation.present? && operation.state.in?(%w[signed completed review]) && operation.fingerprint == fingerprint
        end
      end

      # The kind the buyer chose, as the storefront sent it. Anything but a
      # short text is refused, the same way as an unknown kind.
      def requested_program(external_data)
        value = external_data.to_h.with_indifferent_access[:program]
        return nil if value.blank?
        return value if value.is_a?(String) && value.length <= 20

        raise Spree::Core::GatewayError, message('unavailable')
      end

      # A signed or settled contract stays whatever program was asked, as
      # before. An open one is kept only for the same program.
      def keeps_program?(session, program)
        operation = session.installment_operation
        operation.state.in?(%w[signed completed review canceling]) || program.nil? || program == operation.program
      end

      # The kinds the gateway offers now. The buyer's choice must be one of
      # them; without a choice the first one is used.
      def offered_program(order, account, requested)
        offered = Programs.list(order, account:).map { |row| row[:program] }
        program = requested || offered.first
        raise Spree::Core::GatewayError, message('unavailable') unless program && offered.include?(program)

        program
      rescue Client::Error
        raise Spree::Core::GatewayError, message('unavailable')
      end

      def open_payment_sessions(owner)
        owner.payment_sessions.where(payment_method: self, status: OPEN_STATUSES).order(:id).to_a
      end

      def synchronize(session)
        Sync.call(session)
      rescue Client::Unavailable, Client::Refused
        raise Spree::Core::GatewayError, message('busy')
      end

      # A contract the buyer signed or the gateway is still settling is kept
      # whatever the time: the buyer may already have paid it. An open one is
      # kept only while its time has not run out.
      def reusable?(session, fingerprint)
        operation = session.installment_operation
        return false if operation.nil? || operation.fingerprint != fingerprint

        operation.state.in?(%w[signed completed review canceling]) || (operation.state == 'open' && !session.expired?)
      end

      # Closes an earlier open session of this cart. Its operation is canceled
      # at the gateway first, so the buyer can never pay two contracts. A
      # cancel the gateway is still settling is not repeated.
      def retire(session)
        operation = session.installment_operation
        return session.cancel if operation.nil?
        raise Spree::Core::GatewayError, message('busy') if operation.state == 'canceling'

        outcome = remote_cancel(operation, "#{session.prefixed_id}-cancel")
        raise Spree::Core::GatewayError, message('busy') unless outcome == :canceled

        operation.update!(state: 'canceled')
        session.cancel
      end

      # The gateway's state is unknown after a failure, so nothing local is
      # changed by the caller.
      def remote_cancel(operation, key)
        client!.cancel(operation.operation_id, idempotency_key: key)
      rescue Client::Unavailable
        :unavailable
      rescue Client::Refused
        :refused
      end

      # The gateway's answer is final only in Sync. A request that may have
      # reached the gateway is recorded as requested, and its outcome is read later.
      def return_goods(operation, refund_key)
        outcome = client!.return_goods(operation.operation_id, idempotency_key: "#{operation.operation_id}-return")
        case outcome
        when :returned, :returning then success(refund_key, requested: true)
        when :busy then raise Spree::Core::GatewayError, message('return_busy')
        when :payout_in_progress then raise Spree::Core::GatewayError, message('return_payout')
        else raise Spree::Core::GatewayError, message('return_refused')
        end
      rescue Client::Unavailable
        success(refund_key, requested: true)
      rescue Client::Refused
        raise Spree::Core::GatewayError, message('return_refused')
      end

      def apply_cancel(operation, outcome, authorization)
        case outcome
        when :canceled
          operation.update!(state: 'canceled')
          success(authorization)
        when :pending then success(authorization, requested: true)
        when :refused then raise Spree::Core::GatewayError, message('refused')
        else raise Spree::Core::GatewayError, message('unavailable')
        end
      end

      def confirmed(gateway_options)
        prefixed_id = gateway_options[:payment_prefixed_id]
        payment = prefixed_id.present? ? payments.find_by_prefix_id(prefixed_id) : nil
        return Spree::PaymentResponse.new(false, message('not_found')) if payment.nil?
        return Spree::PaymentResponse.new(false, message('not_confirmed')) unless operation_for(payment.response_code)&.state == 'completed'

        success(payment.response_code)
      end

      def refund_key(options)
        originator = options[:originator]
        originator.respond_to?(:prefixed_id) ? "#{originator.prefixed_id}-refund" : "installment-#{SecureRandom.uuid}"
      end

      # Ids the buyer's browser may not choose: the return address is one of
      # two fixed values, so a shared link cannot send the buyer elsewhere.
      def return_url_for(owner)
        site_request = owner.is_a?(Spree::Order) ? SiteRequest.find_by(order_id: owner.id) : nil
        return "https://#{site_request.seller_site.domain}/installment/result" if site_request

        "#{ENV.fetch('CONNECT_STOREFRONT_URL')}/api/installments/return"
      end

      def success(authorization, requested: false)
        Spree::PaymentResponse.new(true, nil, {}, authorization: authorization, requested: requested)
      end

      def message(key)
        I18n.t("connect_market.installments.errors.#{key}")
      end
    end
  end
end
