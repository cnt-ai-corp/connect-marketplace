module ConnectId
  # Connect ID sign-in for surfaces whose login endpoint takes a request body
  # rather than a browser redirect: the seller panel and the storefront.
  #
  # Upstream's OidcStrategy runs the code exchange only in its redirect
  # +callback+, and its +authenticate+ refuses. This subclass makes
  # +authenticate+ exchange an authorization code instead, so the existing
  # POST /api/v3/{seller,store}/auth/login endpoints accept
  # { provider: "zitadel", code: "...", code_verifier: "..." } unchanged.
  #
  # The redirect URI is fixed per registration and never read from the
  # request: the token endpoint requires exactly the one used to authorize.
  class CodeExchangeStrategy < Spree::Authentication::Strategies::OidcStrategy
    prepend PhoneAddressLinking

    class Factory < Spree::Authentication::Strategies::OidcStrategy::Factory
      def build(params:, request_env:, user_class: nil)
        CodeExchangeStrategy.new(params: params, request_env: request_env, user_class: user_class, config: config)
      end

      # What a login page links to: our own start endpoint, which mints the
      # state, nonce and PKCE pair before sending the browser to Connect ID.
      def authorization_url(state:)
        config[:start_url]
      end

      # Connect ID's own authorize URL, for the start endpoint.
      def provider_authorization_url(state:)
        Spree::Authentication::Strategies::OidcStrategy.new(params: {}, request_env: {}, config: config).authorization_url(state: state)
      end
    end

    # @param start_url [String] where sign-in begins on this surface
    # @param provision [Boolean] create an account for an unknown verified
    #   Connect ID user. Customers only: staff and sellers must be invited.
    def self.configure(start_url:, provision: false, **options)
      Factory.new(super(**options).config.merge(start_url: start_url, provision: provision))
    end

    def authenticate
      code = params[:code]
      return authentication_failure(I18n.t('spree.errors.messages.oidc_missing_code')) if code.blank?

      claims = verify_id_token(exchange_code_for_tokens(code).fetch('id_token'))
      resolve_user(claims)
    rescue StandardError => e
      Rails.logger.error("[ConnectId] code exchange failed: #{e.message}")
      authentication_failure(I18n.t('spree.errors.messages.oidc_authentication_failed'))
    end

    private

    def resolve_user(claims)
      linked_before = Spree::UserIdentity.exists?(provider: registry_key, uid: claims['sub'], user_type: user_class.name)
      result = super
      result = provision_user(claims) if !result.success? && account_not_provisioned? && config[:provision]
      seal_password_access(result.value) if result.success? && !linked_before
      result
    end

    # A first Connect ID sign-in by someone with no account yet. Connect ID
    # does not require an email, and an unverified one is never trusted, so
    # without a verified email the account gets a synthetic address instead.
    # A phone-only address is a phone number, so it never becomes the email.
    def provision_user(claims)
      email = claims['email'].presence if email_claim_trusted?(claims) && !SyntheticEmail.phone_address?(claims['email'])
      email ||= SyntheticEmail.for(claims['sub'])

      user = user_class.transaction do
        user_class.create!(
          email: email,
          first_name: claims['given_name'],
          last_name: claims['family_name'],
          metadata: SyntheticEmail.test_account?(claims['email'].presence || email) ? { 'connect_id_test_account' => true } : {}
        ).tap do |created|
          created.identities.create!(provider: registry_key, uid: claims['sub'], info: identity_info(claims))
        end
      end
      @account_not_provisioned = false
      success(user)
    end

    # Once Connect ID owns an account, anything else that could still sign in
    # to it goes: a password set before the link and the sessions it opened.
    # Otherwise whoever registered an address first would keep a way in after
    # its real owner arrived through Connect ID.
    def seal_password_access(user)
      return if user.password_digest.blank?

      user.update_column(:password_digest, nil)
      Spree::RefreshToken.where(user: user).delete_all
    end

    def exchange_code_for_tokens(code)
      form = {
        grant_type: 'authorization_code',
        code: code,
        redirect_uri: config[:redirect_uri],
        client_id: config[:client_id],
        client_secret: config[:client_secret]
      }
      form[:code_verifier] = params[:code_verifier] if params[:code_verifier].present?

      response = post_form(discovery_document.fetch('token_endpoint'), **form)
      raise "token endpoint returned #{response.code}" unless response.is_a?(Net::HTTPSuccess)

      JSON.parse(response.body)
    end
  end
end
