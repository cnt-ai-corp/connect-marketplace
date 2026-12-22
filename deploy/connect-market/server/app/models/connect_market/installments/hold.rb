module ConnectMarket
  module Installments
    # Keeps the goods of an open contract reserved while the buyer signs and
    # pays. A hold that has already run out is never revived: the goods may
    # have been sold since, so the stock is checked again first.
    module Hold
      GRACE = 15.minutes

      def self.extend(session)
        owner = session.owner
        return false if owner.nil?

        holds = Spree::StockReservation.for_order(owner)
        if holds.empty? || holds.expired.exists?
          return false unless Spree::StockReservations::Reserve.call(cart: owner).success?

          holds = Spree::StockReservation.for_order(owner)
          # Reserve succeeds without holding anything when no shelf can cover the lines.
          return false if holds.empty? && owner.line_items.any? && Spree::StorePreferences.read(owner.store, :stock_reservations_enabled)
        end

        floor = [Time.current, session.expires_at].compact.max + GRACE
        holds.each { |hold| hold.update!(expires_at: [hold.expires_at, floor].max) }
        true
      end
    end
  end
end
