module ConnectMarket
  # The sections of the seller's site. A deleted section keeps its products.
  class SellerSiteSectionsController < Spree::Api::V3::Seller::BaseController
    SECTION_FIELDS = %i[name slug description meta_title meta_description].freeze

    scoped_resource :products

    before_action :require_site

    rescue_from ActiveRecord::RecordInvalid do |error|
      render_validation_error(error.record.errors)
    end

    def create
      section = ConnectMarket::SellerSites::SaveSection.call(site: site, **section_fields(nil))

      render json: { data: site.section_payload(section) }, status: :created
    end

    def update
      section = find_section
      section = ConnectMarket::SellerSites::SaveSection.call(site: site, section: section, **section_fields(section))

      render json: { data: site.section_payload(section) }
    end

    def destroy
      find_section.destroy!

      head :no_content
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

    def find_section
      site.sections.find_by_prefix_id!(params[:id])
    end

    # A field that is not sent keeps its current value when a section changes.
    def section_fields(section)
      current = section ? { name: section.name, slug: section.permalink.split('/').last } : { name: nil, slug: nil }
      given = params.slice(*SECTION_FIELDS).permit(*SECTION_FIELDS).to_h.symbolize_keys

      current.merge(given)
    end
  end
end
