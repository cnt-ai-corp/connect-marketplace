module ConnectMarket
  # The seller's MCP endpoint: `POST /api/v3/seller/mcp`. Stateless: one
  # JSON-RPC message per request. The seller API key authenticates the caller,
  # and the tools reach data only through the Seller API.
  class SellerMcpController < ActionController::API
    def create
      response.headers['Cache-Control'] = 'private, no-store'

      key = ConnectMarket::SellerApiKey.authenticate(bearer_value)
      return refuse('Send a Connect Market seller API key: Authorization: Bearer csk_… and X-Spree-Seller-Id.', :unauthorized) if key.nil?

      header = request.headers['X-Spree-Seller-Id']
      if header.present? && Spree::Seller.decode_own_prefixed_id(header) != key.seller_id
        return refuse('This key belongs to another seller.', :forbidden)
      end

      key.touch_last_used!
      seller = key.seller
      store = seller.store
      context = Spree::AgentTools::Context.new(
        store: store,
        user: key.user,
        ability: Spree::Dependencies.ability_class.constantize.new(key.user, store: store, resource: seller),
        granted_scopes: key.scopes,
        request_headers: request.env.slice(*ConnectMarket::SellerMcp::ApiDispatch::SELLER_FORWARDED_HEADERS)
          .merge('HTTP_X_SPREE_SELLER_ID' => seller.prefixed_id)
      )

      body = ConnectMarket::SellerMcp::Server.for(
        context,
        seller: seller,
        toolsets: ConnectMarket::McpToolsets.requested_from(request),
        read_only: ConnectMarket::McpToolsets.read_only?(request)
      ).handle_json(request.body.read)
      # A JSON-RPC notification has no answer to send back.
      return head :accepted if body.nil?

      render json: body, content_type: 'application/json'
    end

    private

    def bearer_value
      scheme, value = request.headers['Authorization'].to_s.split(' ', 2)
      return unless scheme&.casecmp?('Bearer')

      value.to_s.strip.presence
    end

    def refuse(message, status)
      render json: { jsonrpc: '2.0', id: nil, error: { code: -32_001, message: message } }, status: status
    end
  end
end
