module ConnectMarket
  # Lets a seller member list, create and revoke the seller's API keys.
  # A key cannot manage keys, so requests made with one are refused first.
  class SellerApiKeysController < Spree::Api::V3::Seller::BaseController
    scoped_resource :seller_profile

    prepend_before_action :refuse_api_keys

    def index
      keys = ConnectMarket::SellerApiKey.where(seller: current_seller).order(created_at: :desc).limit(100)

      render json: { data: keys.map { |key| serialize(key) } }
    end

    def create
      key = ConnectMarket::SellerApiKey.new(
        name: params[:name].to_s,
        scopes: Array(params[:scopes]).map(&:to_s),
        expires_at: params[:expires_at].presence,
        seller: current_seller,
        user: current_user
      )

      if key.save
        render json: { data: serialize(key), token: key.plaintext_token }, status: :created
      else
        render_validation_error(key.errors)
      end
    end

    def destroy
      key = ConnectMarket::SellerApiKey.where(seller: current_seller).find_by_prefix_id!(params[:id])
      key.revoke!(by: current_user)

      head :no_content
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

    def serialize(key)
      {
        id: key.prefixed_id,
        name: key.name,
        token_prefix: key.token_prefix,
        scopes: key.scopes,
        created_by: key.user&.prefixed_id,
        created_at: key.created_at&.iso8601,
        last_used_at: key.last_used_at&.iso8601,
        expires_at: key.expires_at&.iso8601,
        revoked_at: key.revoked_at&.iso8601,
        status: key.revoked_at ? 'revoked' : (key.expires_at&.past? ? 'expired' : 'active')
      }
    end
  end
end
