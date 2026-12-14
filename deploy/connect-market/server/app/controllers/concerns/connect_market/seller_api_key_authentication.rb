module ConnectMarket
  # Lets a seller's server call the Seller API with a seller API key (csk_…)
  # in place of a panel session. A key acts as the member who created it, on
  # that key's seller only, and only for the scopes it was given.
  module SellerApiKeyAuthentication
    TOKEN_PREFIX = ConnectMarket::SellerApiKey::PREFIX # 'csk_'

    # Controllers a key may never reach: sign-in, the person's own account,
    # team and invitations. Keys are for catalogue, stock and orders.
    KEY_REFUSED_CONTROLLERS = %w[
      spree/api/v3/seller/auth
      spree/api/v3/seller/me
      spree/api/v3/seller/team
      spree/api/v3/seller/invitations
      spree/api/v3/seller/invitation_acceptances
      spree/api/v3/seller/password_resets
      spree/api/v3/seller/onboarding
      spree/api/v3/seller/profile
    ].freeze

    def authenticate_user
      return super unless seller_api_key_request?

      key = seller_api_key
      @current_user = key&.user
      key&.touch_last_used!
    end

    def require_authentication!
      if seller_api_key_request? && key_refused_here?
        render_error(code: Spree::Api::V3::ErrorHandler::ERROR_CODES[:access_denied],
                     message: I18n.t('connect_market.errors.seller_api_keys.cannot_be_used_here'),
                     status: :forbidden)
        return false
      end

      super
    end

    private

    def seller_api_key_token
      return @seller_api_key_token if defined?(@seller_api_key_token)

      scheme, value = request.headers['Authorization'].to_s.split(' ', 2)
      value = value.to_s.strip
      @seller_api_key_token = scheme&.casecmp?('Bearer') && value.start_with?(TOKEN_PREFIX) ? value : nil
    end

    def seller_api_key
      return @seller_api_key if defined?(@seller_api_key)

      @seller_api_key = seller_api_key_token && ConnectMarket::SellerApiKey.authenticate(seller_api_key_token)
    end

    def seller_api_key_request?
      seller_api_key_token.present?
    end

    def key_refused_here?
      KEY_REFUSED_CONTROLLERS.any? { |prefix| controller_path.start_with?(prefix) }
    end

    # A key implies its seller, so a header naming any other seller is refused.
    def resolve_current_seller
      return super unless seller_api_key_request?

      key = seller_api_key
      return nil unless key

      header = request.headers[Spree::Api::V3::Seller::SellerContext::SELLER_HEADER]
      return key.seller if header.blank? || Spree::Seller.decode_own_prefixed_id(header) == key.seller_id

      nil
    end

    # A key never grants more than its owner holds: its scopes narrow the
    # owner's role, they do not widen it.
    def delegated_permission_keys
      key = seller_api_key
      return super unless seller_api_key_request? && key

      key.permission_keys
    end

    def rate_limit_bucket
      # Only a real key gets its own bucket; a made-up csk_ value shares the
      # caller's IP bucket, so guessing keys stays rate limited.
      return super unless seller_api_key

      "csk:#{seller_api_key.prefixed_id}"
    end
  end
end
