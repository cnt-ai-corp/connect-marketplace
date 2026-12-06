# T13 — Buyer OAuth: store resource, `shop` scope and consent API

Read `README.md` in this folder first. T06 must be finished: it prepends the same `Spree::Api::V3::Oauth::AuthorizationsController`. Do not touch its files. Read the RFC addendum (decisions 15–17 and "Design: buyer OAuth flow") in `docs/plans/connect-market-platform-integrations.md`.

## Goal

A buyer can grant an AI client access to their own shopping, through OAuth:
- the OAuth server knows a second protected resource, `/api/v3/store`, with the scope `shop`;
- `/oauth/authorize` for that resource sends the browser to the storefront consent page, not to the dashboard;
- a JSON consent API for signed-in customers lets the storefront page show the request, then approve or deny it.

## You own these files

Create:
- `deploy/connect-market/server/config/initializers/connect_market_buyer_oauth.rb`
- `deploy/connect-market/server/app/controllers/concerns/connect_market/buyer_oauth.rb`: the modules below
- `deploy/connect-market/server/app/controllers/connect_market/buyer_oauth_authorizations_controller.rb`
- `deploy/connect-market/server/spec/requests/connect_market/buyer_oauth_spec.rb`

Edit:
- `deploy/connect-market/server/config/routes.rb`: add the three consent routes (step 4).
- `deploy/connect-market/compose.yml` and `deploy/connect-market/env.example`:
  - add `CONNECT_BUYER_OAUTH_CLIENT_IDS` (comma-separated client UIDs, empty by default);
  - add `CONNECT_STOREFRONT_URL` (default `https://${SPREE_HOST}`) to the `web` service.

## Forbidden

- Anything under `spree/`, `packages/` or the storefront repo.
- Changing the staff flow: a request without the store resource must behave exactly as before, including T06's cookie.
- Granting any scope other than `shop` to a customer.

## Step 1 — read (do not edit)

- `spree/api/lib/spree/api/oauth.rb`:
  - `register_resource`, `resources`, `resource_identifier`, `indicators_valid?`, `staff_scope_keys`, `refresh_scopes!`;
  - the Doorkeeper block: `use_polymorphic_resource_owner`, `optional_scopes`, `force_pkce`.
- `spree/api/lib/spree/api/engine.rb` line ~51: how `:admin` is registered.
- `spree/api/app/controllers/spree/api/v3/oauth/authorizations_controller.rb`: `new`, `consent_url`, `FORWARDED_PARAMETERS`.
- `spree/api/app/controllers/spree/api/v3/oauth/metadata_controller.rb`: `show` uses `staff_scope_keys` for every resource.
- `spree/api/app/controllers/spree/api/v3/admin/oauth/authorizations_controller.rb`: the consent controller to mirror. Note `load_pre_authorization`, `pre_authorization_params`, `granted_code_request`, `code_request`, `render_redirect`.
- `deploy/connect-market/server/app/controllers/concerns/connect_market/admin_return_to.rb` (T06): it also prepends `new`. Your prepend must call `super` when the request is not for the store resource, so both work.
- `spree/api/app/controllers/spree/api/v3/store/base_controller.rb` and its concerns: how a customer JWT is authenticated (`current_user`), and how the publishable key is required.

## Step 2 — resource and scope (initializer)

```ruby
Rails.application.config.to_prepare do
  Spree::Api::Oauth.register_resource(:store, '/api/v3/store')
  ConnectMarket::BuyerOauth.install!
end
```

`ConnectMarket::BuyerOauth.install!` must be idempotent (skip if `ancestors.include?`). It:
1. Prepends `ScopesWithShop` to `Spree::Api::Oauth.singleton_class`, overriding `refresh_scopes!`: call `super`, then set Doorkeeper's optional scopes to `staff_scope_keys + ['shop']` the same way the original does (`::Doorkeeper::OAuth::Scopes.from_array(...)`). Then call `Spree::Api::Oauth.refresh_scopes!` once.
   - Do **not** change `staff_scope_keys`: the admin consent and admin metadata must not offer `shop`.
   - Check the admin consent filters scopes by `staff_permission_keys` (it does), so `shop` can never be granted to staff.
2. Prepends `AuthorizeRoutesBuyers` to `Spree::Api::V3::Oauth::AuthorizationsController`, overriding `new`:
   - if `buyer_resource_requested?`, then `redirect_to buyer_consent_url, allow_other_host: true` and return;
   - else `super`.
   - `buyer_resource_requested?`: `params[:resource]` parses with `URI.parse` and its path equals `Spree::Api::Oauth.resources[:store]`. Rescue `URI::InvalidURIError` → false.
   - `buyer_consent_url`: `"#{ENV.fetch('CONNECT_STOREFRONT_URL', request.base_url)}/ru/ru/account/agents/authorize?#{query}"`, where `query` is `params.permit(*FORWARDED_PARAMETERS).to_h.compact_blank.to_query`. The storefront redirects to the buyer's own market and locale if needed.
3. Prepends `MetadataScopesPerResource` to `Spree::Api::V3::Oauth::MetadataController`, overriding `show`:
   - when `params[:resource_key] == 'store'`, render the same document as the original, but with `scopes_supported: ['shop']` and `resource_documentation: "#{request.base_url}/"`;
   - otherwise `super`.
   - Read the original first. The simplest safe way: call `super`, parse `response.body`, set the two fields, and write the body back, exactly as T02 does for the discovery document.

## Step 3 — consent API controller

`ConnectMarket::BuyerOauthAuthorizationsController < Spree::Api::V3::Store::BaseController` (check the real class name).
- Requires a signed-in customer (`current_user` present and `is_a?(Spree.user_class)`); otherwise 401 through the Store API's normal error renderer.
- Refuses clients not in `CONNECT_BUYER_OAUTH_CLIENT_IDS` (split on commas, strip) and clients not belonging to the current store: 404 "Unknown application."
- `load_pre_authorization`, as in the admin controller, but:
  - resource owner `current_user` (the customer);
  - `scope: 'shop'`;
  - `resource: "#{request.base_url}#{Spree::Api::Oauth.resources[:store]}"`.
- `show` renders:
  ```json
  { "client_name": "…", "scopes": ["shop"], "redirect_host": "claude.ai", "resource": "…" }
  ```
  `redirect_host` is the host of the redirect URI (or `localhost`).
- `create`: authorize, then render `{ redirect_uri: "…code=…" }`.
- `destroy`: deny, then render `{ redirect_uri: "…error=access_denied…" }`.
- Copy the private helpers you need from the admin controller **by reading them**, not by inheriting from the admin controller. Keep only what is needed.

Email is optional. Nothing here reads the customer's email.

## Step 4 — routes

```ruby
scope '/api/v3/store/connect/oauth', module: 'connect_market', defaults: { format: :json } do
  get 'authorization', to: 'buyer_oauth_authorizations#show'
  post 'authorization', to: 'buyer_oauth_authorizations#create'
  delete 'authorization', to: 'buyer_oauth_authorizations#destroy'
end
```

## Step 5 — spec

Setup:
- a default store;
- a customer (`create(:customer)`, or the factory upstream Store API specs use);
- a store publishable key (read an upstream Store API request spec for the factory and header);
- an OAuth application for the store, with redirect URI `http://localhost:3118/callback`, whose UID you put in `ENV['CONNECT_BUYER_OAUTH_CLIENT_IDS']` around each example (`around { |ex| ClimateControl…` if available, otherwise set and restore `ENV` manually);
- PKCE: `verifier = SecureRandom.urlsafe_base64(48)`, `challenge = Base64.urlsafe_encode64(Digest::SHA256.digest(verifier), padding: false)`.

Cases:
1. `GET /api/v3/oauth/protected-resource/store` → 200, `scopes_supported == ['shop']`. `GET /api/v3/oauth/protected-resource/admin` still does not include `shop`.
2. `GET /oauth/authorize?...&resource=http://www.example.com/api/v3/store` → 302 to a URL containing `/account/agents/authorize?` and the same `client_id`.
3. The same without `resource` (or with the admin resource) → 302 to the dashboard consent URL, as before.
4. `GET /api/v3/store/connect/oauth/authorization?...` with a customer JWT → 200 with the client name and `["shop"]`.
5. `POST` → 200 with a `redirect_uri` containing `code=`. Exchange it at `POST /oauth/token` with `grant_type=authorization_code`, `code`, `redirect_uri`, `client_id`, `code_verifier` and `resource` → 200, with an `access_token`. The stored token's `resource_owner` is the customer, `scopes` is `shop`, and `resource` includes `/api/v3/store`.
6. `DELETE` → 200, `redirect_uri` contains `error=access_denied`.
7. A client not in the allow-list → 404.
8. No customer session → 401.
9. A staff (admin user) JWT on the consent API → refused (401 or 403).

Run `deploy/connect-market/server/script/vps-rspec.sh t13 spec/requests/connect_market/buyer_oauth_spec.rb`, then the full suite with id `t13`. T06's spec must still pass.

## Checklist

- [ ] No file under `spree/` changed.
- [ ] Store resource registered; protected-resource metadata for `store` says `shop`; admin metadata unchanged.
- [ ] `/oauth/authorize` sends store-resource requests to the storefront, and everything else to the dashboard as before.
- [ ] Consent API works only for signed-in customers and allow-listed clients.
- [ ] Token exchange gives a customer-owned token with scope `shop` and audience `/api/v3/store`.
- [ ] Spec passes; full suite passes (including T06).

## Amendment — security requirements and interaction with T06 (required)

1. **T06 already prepends `AuthorizationsController#new`** (`ConnectMarket::AdminReturnTo::AuthorizeRemembersConsent`). It sets the staff return cookie only when `resource` is blank or names the admin resource. If your buyer flow passes through `/oauth/authorize`, it must send the buyer resource and must not call into the dashboard redirect: route buyer clients to the storefront consent page **before** `super`. Your module is prepended after T06's, so it runs first. Write this order down in your initializer comment. Add a spec showing that a buyer authorize request sets no `cm_admin_return_to` cookie and never redirects to `/dashboard`.
2. **The grant-issuing endpoint** that the T15 consent page calls must:
   - require a customer session JWT, never a publishable key alone;
   - require PKCE with S256 (reject `plain` and missing challenges);
   - match `redirect_uri` exactly against the client's registered URIs;
   - issue codes that live 60 seconds at most and work only once;
   - return `state` unchanged;
   - bind the grant's `resource` to the buyer MCP resource.
   Each rule needs one spec case.
3. **The consent page** (T15) must send `Content-Security-Policy: frame-ancestors 'none'`. Put that requirement into T15's checklist when you hand off.
4. **Pre-registered clients.** Before you write any redirect URI for Claude, ChatGPT or Cursor, confirm it from each vendor's current official documentation (use WebSearch or WebFetch). Cite the URL in a code comment. If you cannot confirm a URI, leave that client out and say so in NOTES.
5. **Audience.** Staff tokens are recognised by `token.resource` matching `Spree::Api::Oauth.resources[:admin]` (`admin_audience_matches?`). Register the buyer resource with `Spree::Api::Oauth.register` (or the method `oauth.rb` line ~61 exposes) from our initializer, and give buyer tokens only that resource.
