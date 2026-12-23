module ConnectMarket
  module Installments
    # The only boundary to the installment gateway. Nothing is set as the
    # adapter until the gateway is described, so production raises
    # NotImplementedError only if someone calls a method without one.
    class Client
      class Error < StandardError; end
      class Unavailable < Error; end # network or 5xx: the outcome is unknown, retry
      class Refused < Error; end # final refusal
      class SignatureError < Error; end

      # The QR link, the waiting flag and the down payment are optional: a gateway that does not send them still works.
      # The down payment is the first instalment the buyer pays the seller directly, before the order exists.
      # The seller's page link is optional and is never shown to the buyer.
      DownPayment = Data.define(:amount_minor, :state, :expires_at, :claimed_at, :seller_url) do
        def initialize(seller_url: nil, **) = super
      end
      DOWN_PAYMENT_STATES = %w[not_requested awaiting not_received received canceled].freeze

      Operation = Data.define(:id, :state, :url, :expires_at, :amount_minor, :currency, :cancelable, :reason,
                              :qr_url, :awaiting_customer, :down_payment) do
        def initialize(qr_url: nil, awaiting_customer: false, down_payment: nil, **) = super
      end
      Event = Data.define(:id, :operation_id, :occurred_at)
      STATES = %w[open signed completed canceling declined expired canceled review returning returned].freeze
      # Kinds the gateway may name. Any other kind is dropped, never shown.
      PROGRAMS = %w[bnpl murabaha].freeze

      class_attribute :adapter

      def self.current = adapter

      def create(request, idempotency_key:)
        raise NotImplementedError
      end

      # => Array of { program:, title:, subtitle:, example: }, possibly empty
      def programs(request)
        raise NotImplementedError
      end

      # => { valid_until: Time, options: Array }, options possibly empty
      def calculator(request)
        raise NotImplementedError
      end

      # => Hash of the completed contract's summary, or nil
      def summary(operation_id)
        raise NotImplementedError
      end

      def fetch(operation_id)
        raise NotImplementedError
      end

      def cancel(operation_id, idempotency_key:)
        raise NotImplementedError
      end

      def fulfill(operation_id, idempotency_key:)
        raise NotImplementedError
      end

      # => :returned, :returning, :busy, :payout_in_progress or :refused
      def return_goods(operation_id, idempotency_key:)
        raise NotImplementedError
      end

      def verify_event(raw_body, headers)
        raise NotImplementedError
      end
    end
  end
end
