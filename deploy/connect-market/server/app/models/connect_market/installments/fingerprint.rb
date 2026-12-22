module ConnectMarket
  module Installments
    # Everything the buyer agreed to. The contract names the goods, so a
    # swapped item at the same price still changes the fingerprint.
    module Fingerprint
      def self.for(purchase)
        lines = purchase.line_items.map { |line| [line.variant_id, line.quantity, amount(line.price)].join('|') }
        parts = lines.sort + [
          amount(purchase.delivery_total),
          amount(purchase.discount_total),
          amount(purchase.total),
          purchase.currency,
          amount(purchase.total_applied_store_credit),
          purchase.gift_card_id.to_s
        ]
        Digest::SHA256.hexdigest(parts.join("\n"))
      end

      # Two decimal places as text, computed in kopecks to avoid Float.
      def self.amount(value)
        cents = (value.to_d * 100).round.to_i
        whole, rest = cents.abs.divmod(100)
        "#{'-' if cents.negative?}#{whole}.#{rest.to_s.rjust(2, '0')}"
      end
      private_class_method :amount
    end
  end
end
