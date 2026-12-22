module ConnectMarket
  module PaymentMethods
    # The buyer settles with the seller by agreement. The marketplace takes no
    # part in the money, so it pays the seller no transfer for these orders.
    class DirectToSeller < Spree::PaymentMethod::Check
      def self.api_type
        'direct_to_seller'
      end

      def paid_to_seller?
        true
      end

      def available_for_order?(purchase)
        super && ConnectMarket::SingleSeller.for(purchase).present?
      end
    end
  end
end
