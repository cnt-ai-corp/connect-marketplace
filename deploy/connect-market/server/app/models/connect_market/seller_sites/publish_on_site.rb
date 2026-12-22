module ConnectMarket
  module SellerSites
    # Hook handler for `products.propose.after_propose`. A proposed product of
    # a seller with a site goes on that site's channel, inside the proposal's
    # transaction, so the default-channel approval finds it already listed.
    class PublishOnSite
      def call(context)
        product = context.product
        return unless product.seller

        site = SellerSite.for_seller(product.seller)
        return unless site
        return if product.product_publications.exists?(channel_id: site.channel_id)

        site.channel.add_products([product.id])
        product.product_publications.reset
      end
    end
  end
end
