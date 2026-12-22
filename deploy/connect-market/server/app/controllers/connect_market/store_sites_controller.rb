module ConnectMarket
  # The storefront of a seller's site. The site comes from the channel bound to
  # the publishable key, never from a header, so a key without a site channel
  # gets a 404.
  class StoreSitesController < Spree::Api::V3::Store::BaseController
    def show
      channel = current_api_key&.channel
      site = channel && ConnectMarket::SellerSite.for_channel(channel)
      return render_not_found unless site

      render json: {
        data: {
          domain: site.domain,
          url: site.url,
          seller: { id: site.seller.prefixed_id, name: site.seller.name },
          root_category_id: site.root_category.prefixed_id,
          settings: site.settings
        }
      }
    end

    private

    def render_not_found
      render_error(
        code: Spree::Api::V3::ErrorHandler::ERROR_CODES[:record_not_found],
        message: I18n.t('connect_market.errors.seller_sites.not_found'),
        status: :not_found
      )
    end
  end
end
