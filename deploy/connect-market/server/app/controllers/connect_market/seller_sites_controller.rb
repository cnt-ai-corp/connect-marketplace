module ConnectMarket
  # The seller's own site: its address, its texts and contacts, and its sections.
  # Only the owner's texts and contacts can change here. The site's status and
  # its marketplace listing are staff settings.
  class SellerSitesController < Spree::Api::V3::Seller::BaseController
    scoped_resource :seller_profile

    before_action :require_site

    def show
      render json: { data: serialize(site) }
    end

    def update
      input = params[:settings]
      unless input.is_a?(ActionController::Parameters)
        site.errors.add(:settings, I18n.t('connect_market.errors.seller_sites.settings_not_object'))
        return render_validation_error(site.errors)
      end

      site.settings = merge_settings(site.settings, input.to_unsafe_h)
      return render_validation_error(site.errors) unless site.save

      render json: { data: serialize(site) }
    end

    private

    def site
      @site ||= ConnectMarket::SellerSite.for_seller(current_seller)
    end

    def require_site
      return if site

      render_error(
        code: Spree::Api::V3::ErrorHandler::ERROR_CODES[:record_not_found],
        message: I18n.t('connect_market.errors.seller_sites.not_found'),
        status: :not_found
      )
    end

    # A null value removes the key. Every other key is replaced, and the model checks the result.
    def merge_settings(current, changes)
      changes.each_with_object(current.dup) do |(key, value), merged|
        if value.nil?
          merged.delete(key.to_s)
        else
          merged[key.to_s] = value
        end
      end
    end

    def serialize(site)
      {
        id: site.prefixed_id,
        domain: site.domain,
        url: site.url,
        active: site.active,
        marketplace_auto_publish: site.marketplace_auto_publish,
        settings: site.settings,
        sections: site.sections.map { |section| site.section_payload(section) }
      }
    end
  end
end
