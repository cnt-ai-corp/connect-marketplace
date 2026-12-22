module ConnectMarket
  module Installments
    # The kinds of contract the gateway offers for a purchase. Which kinds are
    # open is decided by the gateway's answer alone: nothing here names one.
    module Programs
      CACHE_TTL = 60.seconds

      # What the storefront shows. An empty list means no kinds are offered,
      # or the gateway refused for good. An unreachable gateway raises
      # Client::Unavailable, so the storefront can say "try again" instead.
      def self.call(purchase)
        return [] if Client.current.nil?
        return [] if purchase.respond_to?(:completed?) && purchase.completed?

        availability = Availability.call(purchase)
        return [] unless availability.ok?

        list(purchase, account: availability.account)
      rescue Client::Refused, Spree::Core::GatewayError
        []
      end

      # Raises Client::Error when the gateway cannot answer, so the gateway
      # can tell an outage from an empty list.
      def self.list(purchase, account:)
        from_request(RequestBuilder.call(purchase, account:, return_url: nil))
      end

      # The storefront's answer for a seller's website, built from the lines
      # only: no order is created to read prices. Raises Client::Unavailable
      # when the gateway cannot be reached; see .call.
      def self.for_site(account:, lines:)
        return [] if Client.current.nil?

        items = lines.map { |line| site_item(line) }
        return [] if items.any?(&:nil?)

        from_request(merchant_id: account.merchant_id, currency: 'RUB', items:, shipping_minor: 0, discount_minor: 0)
      rescue Client::Refused
        []
      end

      def self.from_request(request)
        client = Client.current || raise(Client::Unavailable, 'Installments gateway is not described')
        key = "connect_market:installments:programs:#{Digest::SHA256.hexdigest(request.slice(:merchant_id, :currency, :items, :shipping_minor, :discount_minor).to_json)}"
        Rails.cache.fetch(key, expires_in: CACHE_TTL) { client.programs(request) }
      end

      def self.site_item(line)
        variant = Spree::Variant.not_deleted.find_by_prefix_id(line[:variant_id])
        code = variant && CategoryCode.for_product(variant.product)
        price = variant&.amount_in('RUB')
        return nil if code.nil? || price.nil?

        cents = price * 100 * line[:quantity]
        return nil unless cents.frac.zero?

        { title: variant.product.name, category: code, quantity: line[:quantity], amount_minor: cents.to_i }
      end

      private_class_method :from_request, :site_item
    end
  end
end
