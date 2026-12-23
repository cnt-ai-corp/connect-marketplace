Rails.application.routes.draw do
  # Routes for your own Spree API v3 resources. `bin/rails g spree:api_resource`
  # adds a line here for each resource it generates; you can also add your own.
  Spree::Core::Engine.add_routes do
    namespace :api, defaults: { format: 'json' } do
      namespace :v3 do
        namespace :store do
        end
        namespace :admin do
        end
      end
    end
  end

  # Connect Market — Connect ID sign-in. Drawn before the Spree mount so these
  # take precedence over Spree's own routes for the same paths.
  scope '/api/v3/seller/auth/connect_id', controller: 'connect_id/seller_sessions', defaults: { format: 'json' } do
    get 'start', action: :start, as: :connect_id_seller_start
    get 'callback', action: :callback, as: :connect_id_seller_callback
  end

  scope '/api/v3/seller/connect', module: 'connect_market', defaults: { format: :json } do
    get 'api_keys', to: 'seller_api_keys#index'
    post 'api_keys', to: 'seller_api_keys#create'
    delete 'api_keys/:id', to: 'seller_api_keys#destroy'
    get 'api_key_scopes', to: 'seller_api_key_scopes#index'

    get 'site', to: 'seller_sites#show'
    patch 'site', to: 'seller_sites#update'
    post 'site/sections', to: 'seller_site_sections#create'
    patch 'site/sections/:id', to: 'seller_site_sections#update'
    delete 'site/sections/:id', to: 'seller_site_sections#destroy'
    get 'products/:id/placement', to: 'seller_product_placements#show'
    put 'products/:id/placement', to: 'seller_product_placements#update'

    post 'installments/connection', to: 'seller_installment_connections#create'
    get 'installments/callback', to: 'seller_installment_connections#callback'
    delete 'installments/connection', to: 'seller_installment_connections#destroy'
    get 'installments', to: 'seller_installments#show'
    get 'installments/down_payments', to: 'seller_down_payments#index'
    patch 'installments', to: 'seller_installments#update'
  end

  post '/api/v3/seller/mcp', to: 'connect_market/seller_mcp#create'
  post '/api/v3/store/mcp', to: 'connect_market/buyer_mcp#create'
  get '/api/v3/store/mcp', to: 'connect_market/buyer_mcp#show'

  # Telegram delivers bot updates here, for order notices.
  post '/api/v3/webhooks/connect/telegram', to: 'connect_market/telegram_webhooks#create'

  # Apps that connect by address register themselves (RFC 7591), and find the
  # buyer MCP's sign-in details (RFC 9728) at the well-known paths for it.
  post '/oauth/register', to: 'connect_market/oauth_registrations#create'
  %w[/.well-known/oauth-protected-resource
     /.well-known/oauth-protected-resource/mcp
     /.well-known/oauth-protected-resource/api/v3/store/mcp].each do |path|
    get path, to: 'spree/api/v3/oauth/metadata#show', defaults: { resource_key: 'store_mcp', format: 'json' }
  end
  get '/api/v3/brand/connect-market-mark.svg', to: 'connect_market/brand#mark'

  # Buyer OAuth consent, called by the storefront with the shopper's session.
  scope '/api/v3/store/connect/oauth', module: 'connect_market', defaults: { format: :json } do
    get 'authorization', to: 'buyer_oauth_authorizations#show'
    post 'authorization', to: 'buyer_oauth_authorizations#create'
    delete 'authorization', to: 'buyer_oauth_authorizations#destroy'
  end

  # Connected AI apps: the shopper's own session only, never a buyer OAuth token.
  scope '/api/v3/store/connect', module: 'connect_market', defaults: { format: :json } do
    get 'agent_apps', to: 'buyer_agent_apps#index'
    delete 'agent_apps/:id', to: 'buyer_agent_apps#destroy'
    get 'site', to: 'store_sites#show'
    post 'orders', to: 'store_site_orders#create'
    post 'installments', to: 'store_site_installments#create'
    post 'installments/programs', to: 'store_site_installments#programs'
    post 'installments/calculator', to: 'store_installment_calculators#create'
    get 'carts/:id/installment_programs', to: 'store_installment_programs#index'
    get 'orders/:id/installment', to: 'store_order_installments#show'
    get 'installments/availability', to: 'store_site_installments#availability'
    get 'installments/:token', to: 'store_site_installments#show'
  end

  # With Connect ID as the only way in, every self-service password door is
  # closed too. A password set through any of them would let whoever set it
  # into the account its real owner later reaches through Connect ID.
  if ENV['CONNECT_ID_PASSWORD_LOGIN'] == 'false'
    closed = ->(_env) { [404, { 'content-type' => 'application/json' }, ['{"error":{"code":"not_found","message":"Sign in with Connect ID"}}']] }
    post '/api/v3/store/customers', to: closed
    match '/api/v3/store/password_resets(/:id)', to: closed, via: [:post, :patch]
    match '/api/v3/admin/auth/password_resets(/:id)', to: closed, via: [:post, :patch]
    match '/api/v3/seller/auth/password_resets(/:id)', to: closed, via: [:post, :patch]
  end

  # The app's front door is the dashboard. Spree resolves where it lives:
  # SPREE_DASHBOARD_URL when set, else the /dashboard this app serves, else
  # the Vite dev server in development. 302, not 301, so browsers don't cache
  # it past a change of SPREE_DASHBOARD_URL.
  root to: redirect(status: 302) { Spree::Stores::DashboardUrl.call.presence || '/dashboard' }

  # This line mounts Spree's routes at the root of your application.
  # This means, any requests to URLs such as /products, will go to
  # Spree::ProductsController.
  # If you would like to change where this engine is mounted, simply change the
  # :at option to something different.
  #
  # We ask that you don't use the :as option here, as Spree relies on it being
  # the default of "spree".
  mount Spree::Core::Engine, at: '/'

  # Job dashboard (Mission Control) — inspect, retry, and discard Solid Queue
  # jobs at http://localhost:3000/jobs. Guarded by its own HTTP Basic auth
  # (see config/application.rb), independent of app sessions.
  mount MissionControl::Jobs::Engine, at: "/jobs"

  # Reveal health status on /up that returns 200 if the app boots with no exceptions, otherwise 500.
  # Can be used by load balancers and uptime monitors to verify that the app is live.
  get "up" => "rails/health#show", as: :rails_health_check
end
