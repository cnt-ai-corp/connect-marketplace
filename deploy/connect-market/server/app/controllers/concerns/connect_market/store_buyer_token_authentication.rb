module ConnectMarket
  # Lets an AI app call the Store API with a buyer OAuth token (scope `shop`,
  # issued for the store resource) in place of a storefront session. The token
  # acts as the customer who approved it, on the endpoints a shopper can use
  # themselves. Sign-in, account-destroying, data-rights and payment endpoints
  # refuse it.
  module StoreBuyerTokenAuthentication
    SCOPE = 'shop'.freeze
    REFUSAL_MESSAGE = 'This action is not available to connected apps.'.freeze

    # [controller_path, actions]. Actions nil means every action.
    REFUSED_CONTROLLERS = [
      ['spree/api/v3/store/customers', %w[update destroy]],
      ['spree/api/v3/store/auth', nil],
      ['spree/api/v3/store/customer/password_resets', nil],
      ['spree/api/v3/store/customer/data_requests', nil],
      ['spree/api/v3/store/data_requests', nil],
      ['spree/api/v3/store/data_request_confirmations', nil],
      ['spree/api/v3/store/data_request_downloads', nil],
      ['spree/api/v3/store/customer/credit_cards', nil],
      ['spree/api/v3/store/customer/payment_setup_sessions', nil],
      ['spree/api/v3/store/carts/payments', nil],
      ['spree/api/v3/store/carts/payment_sessions', nil],
      ['spree/api/v3/store/company_invitations', nil],
      ['spree/api/v3/store/companies', nil]
    ].freeze

    # Runs before every other callback, so a refused endpoint that skips
    # authentication (sign-in, password reset, token-addressed pages) still
    # refuses the token instead of answering as a guest.
    def self.prepended(base)
      base.prepend_before_action :refuse_buyer_token!
    end

    def authenticate_user
      return super unless buyer_oauth_bearer

      @current_user = buyer_oauth_token&.resource_owner
    end

    def require_authentication!
      return false if refuse_buyer_token!

      super
    end

    private

    def refuse_buyer_token!
      return false unless buyer_oauth_token && buyer_token_refused_here?

      render_error(code: Spree::Api::V3::ErrorHandler::ERROR_CODES[:access_denied],
                   message: REFUSAL_MESSAGE, status: :forbidden)
      true
    end

    # The bearer value when it is an opaque token, not a JWT (a JWT has two dots).
    def buyer_oauth_bearer
      return @buyer_oauth_bearer if defined?(@buyer_oauth_bearer)

      scheme, value = request.headers['Authorization'].to_s.split(' ', 2)
      value = value.to_s.strip
      @buyer_oauth_bearer = scheme&.casecmp?('Bearer') && value.present? && value.count('.') != 2 ? value : nil
    end

    # Only a token for the store resource, owned by a live customer, with the
    # `shop` scope. Anything else is treated as no credential at all.
    def buyer_oauth_token
      return @buyer_oauth_token if defined?(@buyer_oauth_token)

      token = buyer_oauth_bearer && Spree::OauthAccessToken.by_token(buyer_oauth_bearer)
      @buyer_oauth_token = token if buyer_token_usable?(token)
    end

    def buyer_token_usable?(token)
      return false unless token&.accessible?
      return false unless token.scopes.to_a.include?(SCOPE)
      return false unless token.resource_owner.is_a?(Spree.customer_class)

      store_resource?(token) && !anonymized_owner?(token.resource_owner)
    end

    def store_resource?(token)
      expected = Spree::Api::Oauth.resources[:store]
      token.resource.to_s.split.any? do |indicator|
        URI.parse(indicator).path == expected
      rescue URI::InvalidURIError
        false
      end
    end

    # An erased customer stops answering to old tokens, as it does to old JWTs.
    def anonymized_owner?(owner)
      owner.respond_to?(:anonymized?) && owner.anonymized?
    end

    def buyer_token_refused_here?
      REFUSED_CONTROLLERS.any? do |path, actions|
        (controller_path == path || controller_path.start_with?("#{path}/")) &&
          (actions.nil? || actions.include?(action_name))
      end
    end

    # Only a validated buyer token gets its own bucket. An unknown bearer value
    # would otherwise get a fresh bucket on every request. The digest keeps the
    # token itself out of the cache key.
    def rate_limit_bucket
      return super unless buyer_oauth_token

      "oauth:#{Digest::SHA256.hexdigest(buyer_oauth_bearer)}"
    end
  end
end
