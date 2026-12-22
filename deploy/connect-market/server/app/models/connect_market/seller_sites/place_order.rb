module ConnectMarket
  module SellerSites
    # Places an order that a buyer started on a seller's website. The order is
    # a real one in the seller's order list. The buyer pays the seller directly,
    # outside the marketplace, so the order carries a hidden manual payment
    # method and BlockTransfer keeps the marketplace from crediting the seller.
    class PlaceOrder
      class Error < StandardError; end

      Outcome = Data.define(:state, :order)

      MAX_ITEMS = 50
      MAX_QUANTITY = 99
      CLAIM_TTL = 2.minutes
      PAYMENT_METHOD_NAME = 'Оплата продавцу напрямую'.freeze
      MESSENGER_LABELS = { 'whatsapp' => 'WhatsApp', 'telegram' => 'Telegram' }.freeze

      def self.call(**options)
        new(**options).call
      end

      def initialize(site:, reference:, messenger:, items:)
        @site = site
        @reference = reference
        @messenger = messenger
        @items = items
      end

      # @return [Outcome] state is :created, :existing (the reference was
      #   already placed) or :pending (another request is still placing it)
      def call
        check_reference_and_messenger!

        taken = SiteOrder.find_by(seller_site: site, reference: reference)
        return outcome_for(taken) if answered?(taken)

        lines = validated_lines
        claim = claim_reference!(taken)
        return outcome_for(claim) if claim.nil? || answered?(claim)

        place(claim, lines)
      end

      private

      attr_reader :site, :reference, :messenger, :items

      def check_reference_and_messenger!
        raise Error, message(:reference_invalid) unless reference.is_a?(String) && SiteOrder::REFERENCE_FORMAT.match?(reference)
        raise Error, message(:messenger_invalid) unless SiteOrder::MESSENGERS.include?(messenger)
      end

      def validated_lines
        raise Error, message(:items_invalid) unless items.is_a?(Array) && items.size.between?(1, MAX_ITEMS)

        seen = Set.new
        items.map do |row|
          raise Error, message(:items_invalid) unless row.is_a?(Hash)

          quantity = row[:quantity]
          raise Error, message(:quantity_invalid) unless quantity.is_a?(Integer) && quantity.between?(1, MAX_QUANTITY)

          variant = sold_variant(row[:variant_id])
          raise Error, message(:duplicate_variant) unless seen.add?(variant.id)

          { variant_id: variant.prefixed_id, quantity: quantity }
        end
      end

      # Only a variant of this seller's product that is published on this site
      # counts. Anything else gets the same answer, so nothing about other
      # sellers' products shows.
      def sold_variant(variant_id)
        variant = variant_id.is_a?(String) && Spree::Variant.not_deleted.find_by_prefix_id(variant_id)
        product = variant && variant.product
        listed = product && product.seller_id == site.seller_id && listed_on_site?(product)
        raise Error, message(:variant_unavailable) unless listed

        variant
      end

      def listed_on_site?(product)
        Spree::Product.not_discontinued_on(site.channel).published.where(id: product.id)
                      .where(Spree::ProductPublication.table_name => { published_at: [nil, ..Time.current] })
                      .exists?
      end

      # Returns the new claim, a claim another request finished, or nil while
      # another request is still placing the reference. A claim older than
      # CLAIM_TTL that never completed is dropped, with its draft, first.
      def claim_reference!(taken)
        if taken
          return nil if taken.created_at > CLAIM_TTL.ago

          discard_claim(taken)
        end

        create_claim
      end

      def create_claim
        SiteOrder.transaction(requires_new: true) do
          SiteOrder.create!(seller_site: site, reference: reference, messenger: messenger)
        end
      rescue ActiveRecord::RecordNotUnique
        claimed_by_other
      rescue ActiveRecord::RecordInvalid => e
        raise unless e.record.errors.of_kind?(:reference, :taken)

        claimed_by_other
      end

      # Only a finished claim is handed back. An unfinished one belongs to
      # another request, so this one must not place the order.
      def claimed_by_other
        row = SiteOrder.find_by(seller_site: site, reference: reference)
        row if answered?(row)
      end

      def place(claim, lines)
        @claim = claim
        @draft = nil

        result = Spree.order_create_workflow.call(store: site.seller.store, params: order_params(lines))
        raise Error, result.error.presence || message(:not_placed) unless result.success?

        @draft = result.value
        claim.update!(order: @draft)
        @draft.rebuild_fulfillments!
        @draft.save!
        @draft.recalculate_totals!
        raise Error, message(:no_shipment) if @draft.fulfillments.empty?

        @draft.payments.create!(payment_method: manual_payment_method, amount: @draft.total, status: 'pending')
        completed = Spree.order_complete_workflow.call(order: @draft, payment_pending: true, notify_customer: false)
        raise Error, message(:not_placed) unless completed.success?

        Outcome.new(state: :created, order: @draft.reload)
      rescue StandardError
        discard_failed_draft
        raise
      end

      def order_params(lines)
        {
          channel_id: site.channel.prefixed_id,
          email: ConnectId::SyntheticEmail.for("chat-#{SecureRandom.uuid}"),
          items: lines,
          customer_note: "Сайт #{site.domain}, #{reference}, #{MESSENGER_LABELS.fetch(messenger)}",
          metadata: { 'source' => 'seller_site', 'reference' => reference }
        }
      end

      # A draft that never completed is removed with its lines, payment and
      # stock reservations, and then its claim goes. A placed order is never
      # removed. A failure here must not hide the one that started it.
      def discard_failed_draft
        draft = @draft&.reload
        return if draft&.completed?

        draft&.destroy!
        @claim.destroy! if @claim&.persisted?
      rescue StandardError => e
        Rails.error.report(e, handled: true, source: 'connect_market')
      end

      def discard_claim(claim)
        order = claim.order&.reload
        return if order&.completed?

        order&.destroy!
        claim.destroy!
      end

      def answered?(claim)
        claim&.order&.completed? || false
      end

      def outcome_for(claim)
        return Outcome.new(state: :pending, order: nil) unless answered?(claim)

        Outcome.new(state: :existing, order: claim.order)
      end

      # Looked up by store, type and name. A concurrent creation loses to the
      # unique name check and then reads the winner's row.
      def manual_payment_method
        store = site.seller.store
        scope = Spree::PaymentMethod::Check.where(store: store, name: PAYMENT_METHOD_NAME)
        found = scope.order(:id).first
        return found if found

        Spree::PaymentMethod::Check.transaction(requires_new: true) do
          Spree::PaymentMethod::Check.create!(store: store, name: PAYMENT_METHOD_NAME, active: true,
                                              storefront_visible: false, capture_method: 'manual')
        end
      rescue ActiveRecord::RecordInvalid, ActiveRecord::RecordNotUnique
        scope.order(:id).first!
      end

      def message(key)
        I18n.t("connect_market.errors.site_orders.#{key}")
      end
    end
  end
end
