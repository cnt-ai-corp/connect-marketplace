module ConnectMarket
  # The one seller a purchase is paid to. Nil when the basket mixes sellers or
  # holds the operator's own goods, or when store balance or a gift card pays
  # part of it: then the money goes through the marketplace.
  module SingleSeller
    def self.for(purchase)
      return if purchase.gift_card.present?
      return unless purchase.total_applied_store_credit.to_d.zero?

      partitions = Spree::Carts::PartitionBySeller.call(purchase: purchase).value
      return unless partitions&.one?

      seller_id = partitions.first.seller_id
      return if seller_id.nil?

      Spree::Seller.find_by(id: seller_id)
    end
  end
end
