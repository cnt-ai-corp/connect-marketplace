module ConnectMarket
  # Where one of the seller's products is listed: on the seller's site, on the
  # marketplace, and in which of the site's sections. A field that is not sent
  # is left as it is.
  class SellerProductPlacementsController < Spree::Api::V3::Seller::BaseController
    class PlacementError < StandardError
      attr_reader :code

      def initialize(code, message)
        @code = code
        super(message)
      end
    end

    scoped_resource :products

    rescue_from PlacementError do |error|
      render_error(code: error.code, message: error.message, status: :unprocessable_content)
    end

    def show
      product = find_product

      render json: { data: serialize(product, site) }
    end

    def update
      product = find_product
      own_site = flag(:own_site)
      marketplace = flag(:marketplace)
      section_ids = section_ids_param

      return render_site_not_found if (!own_site.nil? || !section_ids.nil?) && site.nil?

      check_marketplace!(product, marketplace)
      sections = section_ids && section_ids.map { |id| site.sections.find_by_prefix_id!(id) }

      ActiveRecord::Base.transaction do
        place_on_site(product, own_site) unless own_site.nil?
        place_on_marketplace(product, marketplace) unless marketplace.nil?
        place_in_sections(product, sections) unless sections.nil?
      end

      render json: { data: serialize(product.reload, site) }
    end

    private

    def site
      @site ||= ConnectMarket::SellerSite.for_seller(current_seller)
    end

    def find_product
      current_seller.products.find_by_prefix_id!(params[:id])
    end

    def render_site_not_found
      render_error(
        code: Spree::Api::V3::ErrorHandler::ERROR_CODES[:record_not_found],
        message: I18n.t('connect_market.errors.seller_sites.not_found'),
        status: :not_found
      )
    end

    def flag(name)
      value = params[name]
      return nil if value.nil?
      return ActiveModel::Type::Boolean.new.cast(value) if [true, false, 'true', 'false'].include?(value)

      raise invalid_value(name)
    end

    def section_ids_param
      value = params[:section_ids]
      return nil if value.nil?
      raise invalid_value(:section_ids) unless value.is_a?(Array) && value.all? { |id| id.is_a?(String) }

      value
    end

    def invalid_value(name)
      PlacementError.new(
        Spree::Api::V3::ErrorHandler::ERROR_CODES[:validation_error],
        I18n.t('connect_market.errors.seller_product_placements.invalid_value', field: name)
      )
    end

    # Staff choose what is on the marketplace. A seller may add a product only
    # when it is already listed there, or when the site may list on the marketplace.
    def check_marketplace!(product, marketplace)
      return unless marketplace
      return if listed_on_marketplace?(product) || site&.marketplace_auto_publish

      raise PlacementError.new(
        'marketplace_needs_staff',
        I18n.t('connect_market.errors.seller_product_placements.marketplace_needs_staff')
      )
    end

    def place_on_site(product, own_site)
      own_site ? site.channel.add_products([product.id]) : site.channel.remove_products([product.id])
    end

    def place_on_marketplace(product, marketplace)
      channel = marketplace_channel(product)
      marketplace ? channel.add_products([product.id]) : channel.remove_products([product.id])
    end

    # Replaces only this site's sections. The product keeps its place in other categories.
    def place_in_sections(product, sections)
      current = placed_sections(product)

      (current - sections).each { |section| section.products.delete(product) }
      (sections - current).each { |section| section.products << product }
    end

    def placed_sections(product)
      return [] unless site

      site.sections.where(id: product.product_categories.select(:category_id)).to_a
    end

    def listed_on_marketplace?(product)
      product.product_publications.exists?(channel_id: marketplace_channel(product).id)
    end

    def marketplace_channel(product)
      product.store.default_channel
    end

    def serialize(product, site)
      own_site = site.present? && product.product_publications.exists?(channel_id: site.channel_id)

      {
        product_id: product.prefixed_id,
        status: product.status,
        own_site: own_site,
        marketplace: listed_on_marketplace?(product),
        section_ids: placed_sections(product).map(&:prefixed_id),
        url: own_site ? site.url_for(product) : nil
      }
    end
  end
end
