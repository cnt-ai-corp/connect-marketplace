module ConnectMarket
  module SellerSites
    # Prepended to Spree::Products::Propose. A seller decides what is on their
    # own site, so a product that only sits there goes on sale without staff
    # review. A product also listed elsewhere, or one whose last review was a
    # rejection, still waits for staff, unless the site may list on the
    # marketplace too.
    module SiteApproval
      private

      def auto_approve?
        super || site_product?
      end

      def site_product?
        return false unless product.seller

        site = SellerSite.for_seller(product.seller)
        return false unless site
        return false if listed_elsewhere?(site) && !site.marketplace_auto_publish

        !last_decided_submission_rejected?
      end

      def listed_elsewhere?(site)
        product.product_publications.where.not(channel_id: site.channel_id).exists?
      end

      # The open submission is still `pending` at this point, so it is skipped.
      def last_decided_submission_rejected?
        product.submissions.where.not(status: 'pending').order(:created_at, :id).last&.rejected? || false
      end
    end
  end
end
