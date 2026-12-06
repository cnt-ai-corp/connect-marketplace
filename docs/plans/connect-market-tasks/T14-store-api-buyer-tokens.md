# T14 — Store API accepts buyer OAuth tokens

Read `README.md` in this folder first. T13 must be finished: buyer OAuth tokens exist, with audience `/api/v3/store` and scope `shop`.

## Goal

A request to the Store API (`/api/v3/store/...`) with:

```
Authorization: Bearer <buyer OAuth access token>
X-Spree-Api-Key: pk_…
```

acts as the customer who approved the token, exactly like a signed-in storefront session. Endpoints that can destroy or take over an account are refused for OAuth tokens. JWT sessions are unchanged. This mirrors T07 for sellers.

## You own these files

Create:
- `deploy/connect-market/server/app/controllers/concerns/connect_market/store_buyer_token_authentication.rb`
- `deploy/connect-market/server/config/initializers/connect_market_store_buyer_tokens.rb`
- `deploy/connect-market/server/spec/requests/connect_market/store_buyer_token_authentication_spec.rb`

## Forbidden

- Anything under `spree/` or `packages/`.
- Any change to JWT or publishable-key behaviour.
- Accepting an OAuth token whose audience is not `/api/v3/store`, or whose owner is not a customer (`Spree.user_class`).

## Step 1 — read (do not edit)

- T07's module `deploy/connect-market/server/app/controllers/concerns/connect_market/seller_api_key_authentication.rb`. Copy its shape: memoized bearer, `authenticate_user` override, refused-controller list, rate-limit bucket.
- `spree/api/app/controllers/concerns/spree/api/v3/jwt_authentication.rb`: `authenticate_user`, `require_authentication!`, `extract_token`.
- `spree/api/app/controllers/concerns/spree/api/v3/admin_authentication.rb`: `admin_oauth_token` and `admin_audience_matches?`. Your audience check is the same, against `Spree::Api::Oauth.resources[:store]`.
- `spree/api/app/controllers/spree/api/v3/store/base_controller.rb` and `resource_controller.rb` (if it exists). Find every base class Store controllers inherit from: `grep -rhoE "class \w+Controller < [A-Za-z:]+" spree/api/app/controllers/spree/api/v3/store | awk '{print $NF}' | sort | uniq -c`. Prepend to each base that does not inherit from another one you already prepend.
- `spree/api/config/routes.rb`, the `namespace :store` block.

## Step 2 — the module

`ConnectMarket::StoreBuyerTokenAuthentication`, prepended like T07:

1. `buyer_oauth_bearer`: the bearer value if it is **not** a JWT (it has no two dots) and is not blank; memoized. Doorkeeper tokens are opaque strings.
2. `buyer_oauth_token`: memoized. `Spree::OauthAccessToken.by_token(buyer_oauth_bearer)`, kept only if:
   - `accessible?`;
   - its `resource` contains an indicator whose path equals `Spree::Api::Oauth.resources[:store]`;
   - `resource_owner.is_a?(Spree.user_class)`;
   - `scopes.to_a.include?('shop')`.
3. `authenticate_user`:
   - when `buyer_oauth_bearer` is present: `@current_user = buyer_oauth_token&.resource_owner`, and never call `super` (the JWT decoder would log the token);
   - otherwise `super`.
4. `require_authentication!`: when a buyer token is used and the controller is refused (below), render 403 with the message `'This action is not available to connected apps.'`; otherwise `super`.
5. `rate_limit_bucket`: for buyer tokens, `"oauth:#{Digest::SHA256.hexdigest(buyer_oauth_bearer)}"`; otherwise `super`.

Refused for OAuth tokens (check the real controller paths with `ls`):
- `spree/api/v3/store/customers`, but only for `update` and `destroy` actions; `show` (`GET /customers/me`) is allowed;
- `spree/api/v3/store/auth` (all actions);
- `spree/api/v3/store/data_requests`, `data_request_confirmations`, `data_request_downloads`;
- `spree/api/v3/store/customer/password_resets` and any `password` controller;
- `spree/api/v3/store/customer/payment_methods`, `credit_cards` or `payment_sources`, if they exist;
- `spree/api/v3/store/carts/payments`, `carts/payment_sessions` (payment stays with the person);
- `spree/api/v3/store/company_invitations`, `companies`.

Write them as a frozen array of `[controller_path, actions_or_nil]`.

## Step 3 — spec

Setup:
- a store;
- a publishable key;
- a customer;
- an OAuth application;
- a buyer token created directly:
  ```ruby
  Spree::OauthAccessToken.create!(
    application: app,
    resource_owner: customer,
    scopes: 'shop',
    resource: 'http://www.example.com/api/v3/store',
    expires_in: 2.hours
  )
  ```
  Check the token's attribute names in `spree/core/app/models/spree/oauth_access_token.rb`, and whether `resource_owner_type` must be set explicitly. Get the plaintext with the model's API: read how upstream specs create admin OAuth tokens (`grep -rln "OauthAccessToken.create" spree/*/spec | head`).

Cases:
1. `GET /api/v3/store/customers/me` with the token and the pk header → 200, the customer's prefixed id.
2. `GET /api/v3/store/customers/me/orders` → 200.
3. `POST /api/v3/store/carts` → 201, and the cart belongs to the customer.
4. `PATCH /api/v3/store/customers/me` → 403.
5. `POST /api/v3/store/data_requests` (the real route) → 403.
6. A token for the admin resource, or owned by an admin user → 401.
7. An expired or revoked token → 401.
8. A token without the `shop` scope → 401.
9. A normal customer JWT still works on `PATCH /api/v3/store/customers/me` (unchanged).
10. A customer without a real email (`email: "#{SecureRandom.hex(4)}@no-email.id.cnt.me"`) → case 1 works.

Run `deploy/connect-market/server/script/vps-rspec.sh t14 spec/requests/connect_market/store_buyer_token_authentication_spec.rb`, then the full suite with id `t14`.

## Checklist

- [ ] No file under `spree/` changed.
- [ ] Buyer tokens act as their customer on the Store API.
- [ ] Wrong audience, wrong owner, missing scope, expired or revoked → 401.
- [ ] Account-destroying, auth and payment endpoints → 403 for tokens.
- [ ] JWT sessions unchanged.
- [ ] Rate-limit bucket uses a digest.
- [ ] Spec passes; full suite passes.

## Amendment — cross-role refusals (required spec cases)

The Store API must not accept, as a buyer token: a staff OAuth token (admin resource), a `csk_` seller key, or a seller JWT. Each request returns 401 and is never treated as a customer.
