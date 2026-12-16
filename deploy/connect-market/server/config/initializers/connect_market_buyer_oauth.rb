# Buyer OAuth for AI apps. The store resource is a second protected resource
# next to admin; its tokens carry the `shop` scope only.
#
# Order of the prepends on Spree::Api::V3::Oauth::AuthorizationsController#new,
# first to last call: ConnectMarket::BuyerOauth::AuthorizeRoutesBuyers (this
# file), then ConnectMarket::AdminReturnTo::AuthorizeRemembersConsent
# (connect_market_admin_return_to.rb), then the upstream action. A store-resource
# request is redirected to the storefront before the admin return cookie or the
# dashboard redirect runs.
#
# Redirect URIs match Doorkeeper's way: exact, except that a loopback host
# (localhost or an IP literal) ignores the port. RFC 8252 section 7.3 says a
# native client listens on a port it picks at run time, so this stays.
Rails.application.config.to_prepare do
  Spree::Api::Oauth.register_resource(:store, '/api/v3/store')
  # The buyer MCP URL as an audience of its own: an app that follows RFC 9728
  # asks for a token for exactly the URL it connects to. Both stay valid, so
  # tokens issued for the older store path keep working.
  Spree::Api::Oauth.register_resource(:store_mcp, '/api/v3/store/mcp')
  ConnectMarket::BuyerOauth.install!
end
