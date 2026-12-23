module ConnectMarket
  module SellerSites
    # Starts an installment contract for a buyer on a seller's website. The
    # browser sends one key per attempt: the same key and cart give back the
    # same contract, and a key whose request is still being placed is :pending.
    class StartInstallment
      class Error < StandardError; end

      # The gateway could not be reached, so the outcome is unknown and the
      # browser may try again.
      class Unavailable < Error; end

      Outcome = Data.define(:state, :request)

      KEY_FORMAT = /\A\h{8}-\h{4}-\h{4}-\h{4}-\h{12}\z/
      PHONE_FORMAT = /\A\+?\d{10,15}\z/
      PHONE_LIMIT = 5
      PHONE_WINDOW = 1.hour
      CLAIM_TTL = 2.minutes
      MAX_REPLACES = 10

      # Whether this site may offer installments at all: the gateway is
      # described, the seller's account is usable, and the mode lets this buyer in.
      def self.open_for_site?(site:, preview_code: nil)
        return false if Installments::Client.current.nil?
        account = Installments::Account.find_by(seller: site.seller)
        return false unless account&.usable?
        return false if account.test_connection_for_live_audience?

        case Installments::Audience.current_mode
        when 'live' then true
        when 'test' then Installments::Audience.preview_code?(preview_code)
        else false
        end
      end

      # The kinds offered for these lines on this site. Nothing is ordered here.
      def self.programs(site:, items:, preview_code: nil)
        return [] unless open_for_site?(site:, preview_code:)

        lines = SellerSites::SiteLines.call(site: site, items: items)
        Installments::Programs.for_site(account: Installments::Account.find_by(seller: site.seller), lines: lines)
      end

      def self.call(**options)
        new(**options).call
      end

      def initialize(site:, key:, items:, contact:, preview_code: nil, program: nil, replaces: [])
        @site = site
        @key = key
        @items = items
        @contact = contact
        @preview_code = preview_code
        @program = program
        @replaces = replaces.nil? ? [] : replaces
        @synced = []
      end

      # @return [Outcome] state is :created, :existing (the key already has a
      #   contract, or an earlier paid contract in replaces is for this same cart)
      #   or :pending (another request is still placing this key)
      def call
        raise Error, message(:key_invalid) unless key.is_a?(String) && KEY_FORMAT.match?(key) && valid_replaces?
        raise Error, message(:unavailable) unless self.class.open_for_site?(site: site, preview_code: preview_code)
        raise Error, message(:unavailable_for_order) unless program.nil? || program.is_a?(String)

        lines = SellerSites::SiteLines.call(site: site, items: items)
        details = contact_details
        taken = Installments::SiteRequest.find_by(seller_site: site, key: key)
        if taken
          return same_contract(taken, lines, details) if taken.operation.present?
          return Outcome.new(state: :pending, request: nil) if taken.created_at > CLAIM_TTL.ago

          discard(taken, strict: true)
        end

        earlier = replaced_contracts
        paid = paid_replaced(earlier, lines)
        return Outcome.new(state: :existing, request: paid) if paid

        guard_phone_limit!(details[:phone])
        return Outcome.new(state: :pending, request: nil) if close_replaced_contracts!(earlier)

        start(lines, details)
      end

      private

      attr_reader :site, :key, :items, :contact, :preview_code, :program, :replaces

      # The gateway is read at most once per contract in one start.
      def sync!(operation)
        return if @synced.include?(operation.id)

        begin
          Installments::Sync.call(operation.payment_session)
        rescue Installments::Client::Unavailable, Installments::Client::Refused
          raise Unavailable, message(:unavailable)
        end
        @synced << operation.id
      end

      def replaced_contracts
        replaces.filter_map { |old_key| Installments::SiteRequest.find_by(seller_site: site, key: old_key) }
      end

      # A paid contract for this cart comes back as it is. The buyer may not have seen its result yet, so
      # nothing is canceled or opened for it. Another cart, or another kind when one is asked, is skipped.
      # A signed contract with a first payment in progress comes back too: the money may already be with the seller.
      def paid_replaced(earlier_requests, lines)
        wanted = cart_lines(lines)
        earlier_requests.each do |earlier|
          operation = earlier.operation
          next if operation.nil? || operation.payment_session.nil?
          next unless cart_of(earlier.order) == wanted
          next if program.present? && operation.program != program

          sync!(operation)
          return earlier if operation.reload.state == 'completed' || operation.down_payment_in_progress?
        end
        nil
      end

      def same_contract(taken, lines, details)
        wanted = cart_lines(lines)
        raise Error, message(:key_reused) unless cart_of(taken.order) == wanted
        # A retry may leave the kind out; a different kind is a new contract.
        raise Error, message(:key_reused) if program.present? && taken.operation.program != program

        order = taken.order
        note = customer_note(details)
        order.update!(customer_note: note) if order && !order.completed? && order.customer_note != note

        Outcome.new(state: :existing, request: taken)
      end

      def valid_replaces?
        replaces.is_a?(Array) && replaces.size <= MAX_REPLACES &&
          replaces.all? { |old| old.is_a?(String) && KEY_FORMAT.match?(old) && old != key }
      end

      # Returns true while an earlier request of this buyer is still being
      # placed: the new contract waits for it.
      def close_replaced_contracts!(earlier_requests)
        earlier_requests.each do |earlier|
          return true if close_replaced!(earlier)
        end
        false
      end

      def close_replaced!(earlier)
        if earlier.operation.nil?
          return true if earlier.created_at > CLAIM_TTL.ago

          discard(earlier, strict: true)
          return false
        end

        cancel_replaced!(earlier.operation)
        false
      end

      # The earlier contract is canceled at the gateway before the new one
      # opens. Its request stays, so its token still shows the buyer a status.
      def cancel_replaced!(operation)
        # The draft of a contract that was declined, expired or canceled is removed a
        # day later. Nothing is open then, so there is nothing to read or cancel.
        return if operation.payment_session.nil?

        sync!(operation)

        state = operation.reload.state
        raise Error, message(:previous_in_progress) if operation.down_payment_in_progress?
        return cancel_open!(operation) if state == 'open' || (state == 'signed' && awaiting_customer?(operation))

        case state
        when 'signed', 'review' then raise Error, message(:previous_in_progress)
        when 'canceling' then raise Unavailable, message(:unavailable)
        end
      end

      # Signed, but the buyer still has a step of their own to take. The gateway lets such a contract be canceled.
      def awaiting_customer?(operation)
        operation.payment_session.external_data&.[]('awaiting_customer') == true
      end

      def cancel_open!(operation)
        begin
          gateway_for_site.cancel_payment_session(payment_session: operation.payment_session)
        rescue Spree::Core::GatewayError
          raise Unavailable, message(:unavailable)
        end

        raise Unavailable, message(:unavailable) unless operation.reload.state == 'canceled'

        # The gateway has let go of the contract, so its held goods are free for the new one.
        Spree::StockReservations::Release.call(owner: operation.payment_session.owner)
      end

      def cart_of(order)
        return [] if order.nil?

        order.line_items.map { |item| [item.variant&.prefixed_id, item.quantity] }.sort
      end

      def cart_lines(lines)
        lines.map { |line| [line[:variant_id], line[:quantity]] }.sort
      end

      def start(lines, details)
        request = begin
          Installments::SiteRequest.create!(seller_site: site, key: key, token: SecureRandom.urlsafe_base64(32),
                                            test_buyer: test_buyer?)
        rescue ActiveRecord::RecordNotUnique, ActiveRecord::RecordInvalid
          return Outcome.new(state: :pending, request: nil)
        end

        begin
          open_contract(request, lines, details)
        rescue StandardError
          discard(request)
          raise
        end

        count_phone!(details[:phone])
        Outcome.new(state: :created, request: request)
      end

      # The test flag is written with the request, before the contract is
      # opened, because the gateway decides who may open it from that flag.
      def open_contract(request, lines, details)
        order = create_draft(request, lines, details)
        raise Error, message(:unavailable_for_order) unless Installments::Availability.call(order).ok?

        session = create_session(gateway_for_site, order)
        request.update!(operation: session.installment_operation)
      end

      # Only the gateway's own answer is classified: a gateway that cannot be
      # reached is 503, every other failure of opening the contract is 422.
      def create_session(gateway, order)
        gateway.create_payment_session(order: order, external_data: { program: program })
      rescue Spree::Core::GatewayError => error
        raise Error, message(:unavailable_for_order) if error.cause.is_a?(Installments::Client::Refused)
        raise Unavailable, message(:unavailable) if error.cause.is_a?(Installments::Client::Error)

        raise Error, error.message
      rescue StandardError => error
        Rails.error.report(error, handled: true, source: 'connect_market.installments.start')
        raise Error, message(:not_placed)
      end

      # Placed by the same workflow as a seller-site order, but not completed:
      # the seller sees it only after the contract is signed and paid.
      def create_draft(request, lines, details)
        result = Spree.order_create_workflow.call(store: site.seller.store, params: order_params(lines, details))
        raise Error, result.error.presence || message(:not_placed) unless result.success?

        draft = result.value
        request.update!(order: draft)
        draft.rebuild_fulfillments!
        draft.save!
        draft.recalculate_totals!
        raise Error, message(:no_shipment) if draft.fulfillments.empty?

        draft
      end

      def order_params(lines, details)
        {
          channel_id: site.channel.prefixed_id,
          email: ConnectId::SyntheticEmail.for("installment-#{SecureRandom.uuid}"),
          items: lines,
          customer_note: customer_note(details),
          metadata: { 'source' => 'seller_site_installment' }
        }
      end

      def customer_note(details)
        "Сайт #{site.domain}, рассрочка. Имя: #{details[:name]}. Телефон: #{details[:phone]}. " \
          "Адрес: #{details[:address]}. Комментарий: #{details[:comment] || '—'}"
      end

      def gateway_for_site
        Installments::Gateway.find_by(store: site.seller.store) || raise(Unavailable, message(:unavailable))
      end

      # The draft goes first, with its sessions, then the request that points
      # at it. A placed order is never removed. A failure here must not hide
      # the one that started it, unless the caller needs the cleanup to hold.
      def discard(request, strict: false)
        order = request.order
        if order && !order.completed?
          order.payment_sessions.destroy_all
          order.destroy!
        end
        request.destroy!
      rescue StandardError => e
        raise if strict

        Rails.error.report(e, handled: true, source: 'connect_market.installments.start')
      end

      def test_buyer?
        Installments::Audience.preview_code?(preview_code)
      end

      def contact_details
        name = text(:name)
        raise Error, message(:name_invalid) unless name&.length&.between?(2, 100)

        phone = text(:phone)&.delete(' ()-')
        raise Error, message(:phone_invalid) unless phone&.match?(PHONE_FORMAT)

        address = text(:address)
        raise Error, message(:address_invalid) unless address&.length&.between?(5, 300)

        comment = text(:comment)
        raise Error, message(:comment_invalid) if comment && comment.length > 500

        { name: name, phone: phone, address: address, comment: comment.presence }
      end

      # Control characters are removed, then the value is checked.
      def text(field)
        value = contact[field]
        value.is_a?(String) ? value.gsub(/[[:cntrl:]]/, '').strip : nil
      end

      # Raw counters: the value is a plain integer in every cache store, so
      # increment works in each of them. The number itself never goes into
      # the cache, only its digest.
      def guard_phone_limit!(phone)
        raise Error, message(:phone_limit) if Rails.cache.read(phone_cache_key(phone), raw: true).to_i >= PHONE_LIMIT
      end

      def count_phone!(phone)
        Rails.cache.write(phone_cache_key(phone), 0, expires_in: PHONE_WINDOW, unless_exist: true, raw: true)
        Rails.cache.increment(phone_cache_key(phone))
      end

      def phone_cache_key(phone)
        "connect_market:installments:phone:#{Digest::SHA256.hexdigest(phone_identity(phone))}"
      end

      # One number written with +7, 7 or 8 is one number for the limit. The
      # order keeps the phone as the buyer wrote it.
      def phone_identity(phone)
        digits = phone.delete('+')
        digits.length == 11 && digits.start_with?('8') ? "7#{digits[1..]}" : digits
      end

      def message(key)
        I18n.t("connect_market.errors.site_installments.#{key}")
      end
    end
  end
end
