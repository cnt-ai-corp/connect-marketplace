module ConnectMarket
  # True when the buyer pays the seller directly, outside the marketplace: an
  # order from a seller's own website, or one paid by a method that says so.
  module PaidToSeller
    def self.order?(order)
      return true if SiteOrder.exists?(order_id: order.id)

      order.settlement_payments.valid.any? do |payment|
        method = payment.payment_method
        method.respond_to?(:paid_to_seller?) && method.paid_to_seller?
      end
    end
  end
end
