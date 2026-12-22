module ConnectMarket
  module SellerSites
    # Gives a seller a site: its channel, a private root category published on
    # that channel, and the site row. Running it again returns the same site.
    class Provision
      def self.call(**options)
        new(**options).call
      end

      def initialize(seller:, domain:, code:)
        @seller = seller
        @domain = domain
        @code = code
      end

      def call
        existing = SellerSite.find_by(seller: seller)
        return existing if existing

        ApplicationRecord.transaction do
          channel = Spree::Channel.find_or_create_by!(store: seller.store, code: code) { |record| record.name = seller.name }
          root = Spree::Category.find_or_create_by!(store: seller.store, permalink: code) { |record| record.name = seller.name }
          channel.publish_records(Spree::Category, [root.id])

          SellerSite.create!(seller: seller, channel: channel, root_category: root, domain: domain)
        end
      end

      private

      attr_reader :seller, :domain, :code
    end
  end
end
