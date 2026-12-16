module ConnectMarket
  # The buyer's MCP endpoint: `POST /api/v3/store/mcp`. Stateless: one
  # JSON-RPC message per request. A buyer OAuth token (scope `shop`, issued for
  # the store resource) authenticates the caller, and the tools reach data only
  # through the Store API, as that customer.
  class BuyerMcpController < ActionController::API
    def create
      response.headers['Cache-Control'] = 'private, no-store'

      token = buyer_token
      return refuse_unauthenticated if token.nil?

      context = Spree::AgentTools::Context.new(
        store: token.application&.store || Spree::Store.default,
        user: token.resource_owner,
        granted_scopes: [ConnectMarket::StoreBuyerTokenAuthentication::SCOPE],
        request_headers: {
          'HTTP_AUTHORIZATION' => request.headers['Authorization'],
          'HTTP_HOST' => request.host_with_port
        }
      )

      body = ConnectMarket::BuyerMcp::Server.for(
        context,
        toolsets: ConnectMarket::McpToolsets.requested_from(request),
        read_only: ConnectMarket::McpToolsets.read_only?(request)
      ).handle_json(request.body.read)
      # A JSON-RPC notification has no answer to send back.
      return head :accepted if body.nil?

      render json: body, content_type: 'application/json'
    end

    # A person who opens the address in a browser reads how to connect; an MCP
    # client that asks for a stream gets the answer the transport defines.
    def show
      return head :method_not_allowed, allow: 'POST' unless request.format.html? || request.headers['Accept'].to_s.include?('text/html')

      render html: BuyerMcpPage.render(request.base_url).html_safe, layout: false
    end

    private

    # Mirrors ConnectMarket::StoreBuyerTokenAuthentication: an opaque token,
    # for the store resource, with `shop`, owned by a live customer. Anything
    # else (a staff token, a seller key, a JWT) counts as no credential.
    def buyer_token
      return @buyer_token if defined?(@buyer_token)

      token = bearer_value && Spree::OauthAccessToken.by_token(bearer_value)
      @buyer_token = buyer_token_usable?(token) ? token : nil
    end

    def buyer_token_usable?(token)
      return false unless token&.accessible?
      return false unless token.scopes.to_a.include?(ConnectMarket::StoreBuyerTokenAuthentication::SCOPE)

      owner = token.resource_owner
      owner.is_a?(Spree.customer_class) && !(owner.respond_to?(:anonymized?) && owner.anonymized?) &&
        store_resource?(token)
    end

    def store_resource?(token)
      token.resource.to_s.split.any? { |indicator| ConnectMarket::BuyerOauth.buyer_resource?(indicator) }
    end

    def bearer_value
      scheme, value = request.headers['Authorization'].to_s.split(' ', 2)
      return unless scheme&.casecmp?('Bearer')

      value.to_s.strip.presence
    end

    # RFC 6750: the challenge tells a client where to sign in, so an app that
    # arrives with no token can start the buyer's consent flow.
    def refuse_unauthenticated
      response.headers['WWW-Authenticate'] = oauth_challenge

      render json: {
        jsonrpc: '2.0',
        id: nil,
        error: {
          code: -32_001,
          message: 'Sign in to Connect Market to continue. Your app will offer that when it reads this response.'
        }
      }, status: :unauthorized
    end

    def oauth_challenge
      format(
        'Bearer realm="%<realm>s", resource_metadata="%<metadata>s", scope="%<scope>s"',
        realm: Spree::Api::Oauth.resource_identifier(:store_mcp, request.base_url),
        metadata: "#{request.base_url}/.well-known/oauth-protected-resource#{Spree::Api::Oauth.resources[:store_mcp]}",
        scope: ConnectMarket::StoreBuyerTokenAuthentication::SCOPE
      )
    end
  end
end
