module ConnectId
  # Connect ID sign-in for the seller panel, which upstream Spree supports only
  # with a password. Reuses the seller auth controller's cookies, checks and
  # rate limits; adds the browser redirect pair the panel needs:
  #
  #   GET /api/v3/seller/auth/connect_id/start     → Connect ID
  #   GET /api/v3/seller/auth/connect_id/callback  → refresh cookie, /sellers
  #
  # The panel then signs in through its usual boot refresh, so no token ever
  # travels in a URL. Both live under the seller auth cookie path, which is
  # what lets the callback read the nonce cookie that start set.
  class SellerSessionsController < Spree::Api::V3::Seller::AuthController
    PROVIDER = 'zitadel'.freeze
    STATE_PURPOSE = 'connect_id/seller_state'.freeze
    STATE_EXPIRY = 15.minutes
    FLOW_COOKIE = :connect_id_seller_flow

    skip_before_action :set_current_seller_context, only: [:start, :callback]
    skip_before_action :authenticate_seller!, only: [:start, :callback]

    rate_limit to: Spree::Api::Config[:rate_limit_login],
               within: Spree::Api::Config[:rate_limit_window].seconds,
               store: Rails.cache, only: [:start, :callback], name: 'connect_id_seller',
               with: -> { redirect_to_panel(error: 'rate_limit_exceeded') }

    def start
      factory = Spree.seller_authentication_strategies[PROVIDER]
      return redirect_to_panel(error: 'invalid_provider') unless factory.respond_to?(:provider_authorization_url)

      nonce = SecureRandom.hex(16)
      verifier = SecureRandom.urlsafe_base64(48)
      cookies.encrypted[FLOW_COOKIE] = base_cookie_attributes.merge(
        value: { nonce: nonce, verifier: verifier }.to_json,
        expires: STATE_EXPIRY.from_now,
        path: COOKIE_PATH,
        httponly: true
      )

      state = Rails.application.message_verifier(STATE_PURPOSE).generate({ nonce: nonce }, expires_in: STATE_EXPIRY)
      challenge = Base64.urlsafe_encode64(Digest::SHA256.digest(verifier), padding: false)
      redirect_to "#{factory.provider_authorization_url(state: state)}&#{{ code_challenge: challenge, code_challenge_method: 'S256' }.to_query}",
                  allow_other_host: true
    end

    def callback
      flow = read_flow_cookie
      cookies.delete(FLOW_COOKIE, path: COOKIE_PATH)
      return redirect_to_panel(error: 'invalid_oauth_state') unless flow && valid_state?(flow['nonce'])

      # The strategy records the identity under params[:provider], so it must
      # match the admin registration and one person keeps one identity row.
      params[:provider] = PROVIDER
      params[:code_verifier] = flow['verifier']
      strategy = authentication_strategy(PROVIDER)
      return if performed?

      result = strategy.authenticate
      unless result.success?
        return redirect_to_panel(error: strategy.account_not_provisioned? ? 'account_not_provisioned' : 'authentication_failed')
      end

      user = result.value
      return redirect_to_panel(error: 'account_deactivated') if account_deactivated?(user)
      return redirect_to_panel(error: 'account_not_provisioned') unless user.seller_member?

      set_refresh_cookie(
        Spree::RefreshToken.create_for(
          user,
          audience: Spree::Api::V3::JwtAuthentication::JWT_AUDIENCE_SELLER,
          request_env: request_env_for_token
        )
      )
      redirect_to_panel
    end

    private

    def read_flow_cookie
      JSON.parse(cookies.encrypted[FLOW_COOKIE].to_s)
    rescue JSON::ParserError
      nil
    end

    def valid_state?(nonce)
      payload = Rails.application.message_verifier(STATE_PURPOSE).verified(params[:state].to_s)
      payload.is_a?(Hash) && nonce.present? &&
        ActiveSupport::SecurityUtils.secure_compare(payload['nonce'].to_s, nonce.to_s)
    end

    def redirect_to_panel(error: nil)
      target = Spree::Sellers::PanelUrl.call(store: current_store)
      target = "#{target}/login?error=#{error}" if error

      redirect_to target, allow_other_host: true
    end
  end
end
