module ConnectMarket
  module SellerSites
    # Hook handler for `seller_transfers.create.validate`. The buyer of an order
    # from a seller's website paid the seller directly, so the marketplace never
    # received the money and must not credit the seller for it.
    class BlockTransfer
      def call(workflow)
        return unless ConnectMarket::PaidToSeller.order?(workflow.order)

        workflow.errors.add(:base, :paid_directly_to_seller, message: I18n.t('connect_market.errors.site_orders.paid_directly'))
        workflow.reject!
      end
    end
  end
end
