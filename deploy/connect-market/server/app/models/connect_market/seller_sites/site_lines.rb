module ConnectMarket
  module SellerSites
    # The lines a buyer on a seller's website may order: one line per variant
    # of this seller's product that is published on this site. Prices are never
    # read from the request.
    class SiteLines
      MAX_ITEMS = 50
      MAX_QUANTITY = 99

      def self.call(**options)
        new(**options).call
      end

      def initialize(site:, items:)
        @site = site
        @items = items
      end

      # @return [Array<Hash>] variant_id (prefixed) and quantity per line
      # @raise [PlaceOrder::Error] when the lines are not orderable here
      def call
        raise PlaceOrder::Error, message(:items_invalid) unless items.is_a?(Array) && items.size.between?(1, MAX_ITEMS)

        seen = Set.new
        items.map do |row|
          raise PlaceOrder::Error, message(:items_invalid) unless row.is_a?(Hash)

          quantity = row[:quantity]
          raise PlaceOrder::Error, message(:quantity_invalid) unless quantity.is_a?(Integer) && quantity.between?(1, MAX_QUANTITY)

          variant = sold_variant(row[:variant_id])
          raise PlaceOrder::Error, message(:duplicate_variant) unless seen.add?(variant.id)

          { variant_id: variant.prefixed_id, quantity: quantity }
        end
      end

      private

      attr_reader :site, :items

      # Only a variant of this seller's product that is published on this site
      # counts. Anything else gets the same answer, so nothing about other
      # sellers' products shows.
      def sold_variant(variant_id)
        variant = variant_id.is_a?(String) && Spree::Variant.not_deleted.find_by_prefix_id(variant_id)
        product = variant && variant.product
        listed = product && product.seller_id == site.seller_id && listed_on_site?(product)
        raise PlaceOrder::Error, message(:variant_unavailable) unless listed

        variant
      end

      def listed_on_site?(product)
        Spree::Product.not_discontinued_on(site.channel).published.where(id: product.id)
                      .where(Spree::ProductPublication.table_name => { published_at: [nil, ..Time.current] })
                      .exists?
      end

      def message(key)
        I18n.t("connect_market.errors.site_orders.#{key}")
      end
    end
  end
end
