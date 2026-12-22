module ConnectMarket
  module Installments
    # Keeps the goods of an open contract reserved while the buyer signs and
    # pays. A hold that has already run out is never revived: the goods may
    # have been sold since, so the stock is checked again first.
    module Hold
      GRACE = 15.minutes
      # The gateway may take longer than usual to answer about a down payment, so the goods stay held longer.
      WAITING_GRACE = 2.hours

      def self.extend(session, waiting: false, deadline: nil)
        owner = session.owner
        return false if owner.nil?

        holds = Spree::StockReservation.for_order(owner)
        if holds.empty? || holds.expired.exists?
          return false unless Spree::StockReservations::Reserve.call(cart: owner).success?

          holds = Spree::StockReservation.for_order(owner)
          # Reserve holds nothing for untracked, backorderable or pre-order lines, and may hold
          # the others. Any line the shelves cannot supply makes the contract unsafe, held or not.
          return false unless stock_supplied?(owner)
        end

        floor = if waiting
                  [Time.current, session.expires_at, deadline].compact.max + WAITING_GRACE
                else
                  [Time.current, session.expires_at].compact.max + GRACE
                end
        holds.each { |hold| hold.update!(expires_at: [hold.expires_at, floor].max) }
        true
      end

      # A variant may appear on several lines: its lines are counted together.
      def self.stock_supplied?(owner)
        owner.line_items.group_by(&:variant).all? do |variant, lines|
          Spree::Stock::Quantifier.new(variant, excluded_order: owner).can_supply?(lines.sum(&:quantity))
        end
      end
      private_class_method :stock_supplied?
    end
  end
end
