module ConnectMarket
  module Installments
    # The create request for the gateway. Every amount is whole kopecks, and
    # the items, shipping and discount must add up to the purchase total, so a
    # tax or fee the request does not show stops the sale instead of leaking.
    class RequestBuilder
      EXPIRES_IN = 30.minutes.to_i

      def self.call(purchase, account:, return_url:, program: nil) = new(purchase, account:, return_url:, program:).call

      def initialize(purchase, account:, return_url:, program: nil)
        @purchase = purchase
        @account = account
        @return_url = return_url
        @program = program
      end

      def call
        items = @purchase.line_items.map { |line| item(line) }
        shipping = minor(@purchase.delivery_total)
        # Promotions are stored as zero or negative amounts.
        discount = -minor(@purchase.discount_total)
        amount = minor(@purchase.total)
        unless items.sum { |row| row[:amount_minor] } + shipping - discount == amount
          raise Spree::Core::GatewayError, 'Сумма рассрочки не совпадает с суммой заказа'
        end

        {
          merchant_id: @account.merchant_id,
          program: @program,
          order_reference: @purchase.prefixed_id,
          currency: @purchase.currency,
          items:,
          shipping_minor: shipping,
          discount_minor: discount,
          amount_minor: amount,
          return_url: @return_url,
          expires_in: EXPIRES_IN
        }
      end

      private

      def item(line)
        code = CategoryCode.for_product(line.product)
        raise Spree::Core::GatewayError, 'Товар не входит в категории рассрочки' if code.nil?

        { title: line.name, category: code, quantity: line.quantity, amount_minor: minor(line.price * line.quantity) }
      end

      def minor(value)
        cents = value.to_d * 100
        raise Spree::Core::GatewayError, 'Сумма содержит долю копейки' unless cents.frac.zero?

        cents.to_i
      end
    end
  end
end
