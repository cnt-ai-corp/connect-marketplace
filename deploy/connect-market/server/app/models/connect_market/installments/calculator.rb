module ConnectMarket
  module Installments
    # The instalment options for a cart, from the gateway's calculator. The
    # price is summed from our own catalogue; a price sent by the browser is
    # never read. Every refusal gives an empty answer, an unreachable gateway raises.
    module Calculator
      EMPTY = { valid_until: nil, options: [].freeze }.freeze
      CACHE_PREFIX = 'connect_market:installments:calculator:'.freeze

      # lines: { variant_id:, quantity: } with an integer quantity
      def self.call(account:, lines:)
        client = Client.current
        return EMPTY if client.nil? || account.nil? || !account.usable? || lines.empty?

        request = request_for(account, lines)
        return EMPTY if request.nil?

        key = CACHE_PREFIX + Digest::SHA256.hexdigest(request.slice(:merchant_id, :currency, :price, :category).to_json)
        cached = Rails.cache.read(key)
        return cached if cached

        answer = client.calculator(request)
        # Kept only until the gateway says the answer expires; an answer that has already expired is not kept.
        ttl = answer[:valid_until] - Time.current
        Rails.cache.write(key, answer, expires_in: ttl) if ttl.positive?
        answer
      rescue Client::Refused
        EMPTY
      end

      def self.request_for(account, lines)
        priced = lines.map { |line| priced_line(line) }
        return nil if priced.any?(&:nil?)

        categories = priced.map { |line| line[:category] }.uniq
        return nil unless categories.one?

        total = priced.sum { |line| line[:amount] }
        return nil unless total.frac.zero?

        { merchant_id: account.merchant_id, currency: 'RUB', price: total.to_i, category: categories.first }
      end

      # Amounts in kopecks, for the quantity of the line
      def self.priced_line(line)
        variant = Spree::Variant.not_deleted.find_by_prefix_id(line[:variant_id])
        code = variant && CategoryCode.for_product(variant.product)
        price = variant&.amount_in('RUB')
        return nil if code.nil? || price.nil?

        { category: code, amount: price * 100 * line[:quantity] }
      end

      private_class_method :request_for, :priced_line
    end
  end
end
