module ConnectMarket
  module Installments
    # Decides whether a purchase may offer installments, and says why not.
    # The reasons are checked in this order.
    class Availability
      Result = Data.define(:reason, :seller, :account) do
        def ok? = reason.nil?
      end

      def self.call(purchase) = new(purchase).call

      def initialize(purchase)
        @purchase = purchase
      end

      def call
        return result(:not_configured) if Client.current.nil?
        return result(:closed) unless Audience.open_to?(@purchase)

        seller = SingleSeller.for(@purchase)
        return result(:several_sellers) if seller.nil?

        account = Account.find_by(seller:)
        return result(:seller_off, seller:) unless account&.usable?
        return result(:closed, seller:, account:) if test_connection_for_live_audience?(account)
        return result(:category, seller:, account:) unless categories_coded?
        return result(:currency, seller:, account:) unless @purchase.currency == 'RUB'
        return result(:amount, seller:, account:) unless @purchase.total.positive?

        result(nil, seller:, account:)
      end

      private

      def result(reason, seller: nil, account: nil)
        Result.new(reason:, seller:, account:)
      end

      # A test shop must not show to everybody, even when the audience is live.
      def test_connection_for_live_audience?(account)
        Audience.current_mode == 'live' && account.current_connection.present? && !account.current_connection.live?
      end

      def categories_coded?
        @purchase.line_items.all? { |line| CategoryCode.for_product(line.product) }
      end
    end
  end
end
