module ConnectMarket
  # The permissions a seller API key may hold, for the key form to offer.
  class SellerApiKeyScopesController < Spree::Api::V3::Seller::BaseController
    scoped_resource :seller_profile

    prepend_before_action :refuse_api_keys

    def index
      grantable = Spree.permissions.grantable_keys(:seller).map(&:to_s)
      keys = Spree.permissions.entries(audience: :seller).map { |entry| entry.key.to_s }

      render json: { data: keys.select { |key| grantable.include?(key) }.map { |key| { key: key } } }
    end

    private

    def refuse_api_keys
      return unless request.headers['Authorization'].to_s.split(' ', 2).last.to_s.start_with?('csk_')

      render_error(
        code: Spree::Api::V3::ErrorHandler::ERROR_CODES[:access_denied],
        message: I18n.t('connect_market.errors.seller_api_keys.cannot_manage_keys'),
        status: :forbidden
      )
    end
  end
end
