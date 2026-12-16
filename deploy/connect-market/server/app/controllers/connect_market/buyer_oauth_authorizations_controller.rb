module ConnectMarket
  # The consent step for buyer OAuth clients, called by the storefront's
  # consent page with the shopper's own session. It mirrors the admin consent
  # controller with three differences: the owner is the signed-in customer, the
  # only scope is `shop`, and the client must be on the allow-list.
  class BuyerOauthAuthorizationsController < Spree::Api::V3::Store::BaseController
    # The longest a code handed to the client may live. Doorkeeper's own
    # default is ten minutes.
    CODE_LIFETIME = 60

    before_action :require_signed_in_customer!
    before_action :require_buyer_client!
    before_action :load_pre_authorization

    def show
      render json: {
        client_name: client_name,
        scopes: [BuyerOauth::SCOPE],
        redirect_host: redirect_host,
        resource: buyer_resource
      }
    end

    # The code is single use, and Doorkeeper revokes it on the first exchange.
    def create
      authorization = code_request.authorize
      code = Rack::Utils.parse_query(URI.parse(authorization.redirect_uri).query)['code']
      Spree::OauthAccessGrant.by_token(code).update!(expires_in: CODE_LIFETIME)

      render_redirect(authorization.redirect_uri)
    end

    def destroy
      render_redirect(code_request.deny.redirect_uri)
    end

    private

    # A publishable key alone never approves a grant: the grant belongs to a
    # person, so the session must be a customer's JWT.
    def require_signed_in_customer!
      return if current_user.is_a?(Spree.customer_class)

      render_error(
        code: Spree::Api::V3::ErrorHandler::ERROR_CODES[:authentication_required],
        message: I18n.t('connect_market.errors.buyer_oauth.sign_in_required'),
        status: :unauthorized
      )
    end

    # Doorkeeper resolves a client id globally, so the store check keeps one
    # store from approving another store's client. Unknown and unlisted
    # clients get the same 404.
    def require_buyer_client!
      return if application && (buyer_client_ids.include?(params[:client_id].to_s) || registered_by_app?)

      render_error(
        code: Spree::Api::V3::ErrorHandler::ERROR_CODES[:record_not_found],
        message: I18n.t('connect_market.errors.buyer_oauth.unknown_application'),
        status: :not_found
      )
    end

    def application
      @application ||= current_store.oauth_applications.find_by(uid: params[:client_id].to_s)
    end

    # A client that registered itself (RFC 7591) holds the `shop` scope and
    # nothing else, which also keeps it away from the staff consent screen.
    def registered_by_app?
      application.scopes.to_a == [BuyerOauth::SCOPE]
    end

    def buyer_client_ids
      ENV.fetch('CONNECT_BUYER_OAUTH_CLIENT_IDS', '').split(',').map(&:strip).compact_blank
    end

    def load_pre_authorization
      @pre_auth = ::Doorkeeper::OAuth::PreAuthorization.new(
        ::Doorkeeper.config,
        pre_authorization_params,
        current_user
      )

      return if @pre_auth.authorizable?

      render_error(
        code: Spree::Api::V3::ErrorHandler::ERROR_CODES[:resource_invalid],
        message: @pre_auth.error_response.body[:error_description].to_s,
        status: :unprocessable_content
      )
    end

    # The scope and the audience are fixed here whatever the client sent, so a
    # buyer grant can never carry a staff permission or another resource.
    def pre_authorization_params
      params.permit(
        :client_id, :redirect_uri, :response_type, :state, :response_mode,
        :code_challenge, :code_challenge_method
      ).to_h.symbolize_keys.merge(scope: BuyerOauth::SCOPE, resource: buyer_resource)
    end

    # The storefront calls this controller over an internal address, but the
    # AI app uses the grant on the public host, so the public origin wins.
    # The audience is the one the app asked for when it is a buyer audience,
    # else the buyer MCP URL.
    def buyer_resource
      origin = ENV['SPREE_HOST'].presence ? "https://#{ENV['SPREE_HOST']}" : request.base_url
      requested = params[:resource].to_s
      path = BuyerOauth.buyer_resource?(requested) ? URI.parse(requested).path : Spree::Api::Oauth.resources[:store_mcp]
      "#{origin}#{path}"
    end

    def client_name
      @pre_auth.client&.application&.name.presence || I18n.t('connect_market.buyer_oauth.default_application_name')
    end

    def redirect_host
      URI.parse(@pre_auth.redirect_uri.to_s).host.presence || 'localhost'
    rescue URI::InvalidURIError
      'localhost'
    end

    def code_request
      @code_request ||= ::Doorkeeper::OAuth::CodeRequest.new(@pre_auth, current_user)
    end

    def render_redirect(uri)
      render json: { redirect_uri: uri }
    end
  end
end
