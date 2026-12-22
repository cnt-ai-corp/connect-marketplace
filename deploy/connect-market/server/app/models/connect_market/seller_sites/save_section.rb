module ConnectMarket
  module SellerSites
    # Creates or changes one section of a site. A section is a child of the
    # site's root category and is published on the site's channel only.
    # A nil description or meta field leaves that field as it is.
    class SaveSection
      def self.call(**options)
        new(**options).call
      end

      def initialize(site:, name:, slug:, section: nil, description: nil, meta_title: nil, meta_description: nil)
        @site = site
        @name = name
        @slug = slug
        @section = section
        @description = description
        @meta_title = meta_title
        @meta_description = meta_description
      end

      def call
        category = section || Spree::Category.new(store: site.root_category.store, parent: site.root_category)
        validate_slug!(category)

        category.name = name
        category.slug = slug
        category.description = description unless description.nil?
        category.meta_title = meta_title unless meta_title.nil?
        category.meta_description = meta_description unless meta_description.nil?
        category.save!

        site.channel.publish_records(Spree::Category, [category.id])
        category
      end

      private

      attr_reader :site, :name, :slug, :section, :description, :meta_title, :meta_description

      def validate_slug!(category)
        return if slug.to_s.match?(SellerSite::SLUG_FORMAT)

        category.errors.add(:permalink, I18n.t('connect_market.errors.seller_sites.slug_format'))
        raise ActiveRecord::RecordInvalid, category
      end
    end
  end
end
