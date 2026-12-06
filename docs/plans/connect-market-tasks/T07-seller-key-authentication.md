# T07 — Seller API accepts seller API keys

Read `README.md` in this folder first. T01 must be finished: `ConnectMarket::SellerApiKey` exists.

## Goal

A seller's own website or script calls the Seller API (`/api/v3/seller/...`) with:

```
Authorization: Bearer csk_…
X-Spree-Seller-Id: sel_…
```

The request then acts as the person who created the key, on that key's seller only, limited to the key's scopes. Nothing changes for normal seller panel sessions (JWT).

## You own these files

Create:
- `deploy/connect-market/server/app/controllers/concerns/connect_market/seller_api_key_authentication.rb`
- `deploy/connect-market/server/config/initializers/connect_market_seller_api_keys.rb`
- `deploy/connect-market/server/spec/requests/connect_market/seller_api_key_authentication_spec.rb`

## Forbidden

- Anything under `spree/` or `packages/`.
- Any change to how JWT requests behave.
- Logging or rendering the plaintext token.

## Step 1 — read (do not edit)

- `spree/api/app/controllers/concerns/spree/api/v3/jwt_authentication.rb`:
  - `authenticate_user` sets `@current_user` from the bearer JWT;
  - `require_authentication!` calls `authenticate_user`, then renders 401 if `current_user` is nil;
  - `extract_token` reads the bearer value.
- `spree/api/app/controllers/concerns/spree/api/v3/seller/seller_context.rb`:
  - `set_current_seller_context` calls `authenticate_user`, then `require_current_seller!`;
  - private `resolve_current_seller` turns `X-Spree-Seller-Id` into a seller the user belongs to.
- `spree/api/app/controllers/concerns/spree/api/v3/scoped_authorization.rb`, lines ~260–300:
  - `staff_permission_keys` = what the user's role holds ∩ `delegated_permission_keys`;
  - `delegated_permission_keys` returns nil when there is no delegated credential (no narrowing).
- `spree/api/app/controllers/concerns/spree/api/v3/rate_limit_headers.rb`: `rate_limit_bucket`.
- `spree/api/app/controllers/spree/api/v3/seller/base_controller.rb` and `resource_controller.rb`.

## Step 2 — the module

`ConnectMarket::SellerApiKeyAuthentication`, a plain Ruby module (not a Concern), prepended to both `Spree::Api::V3::Seller::BaseController` and `Spree::Api::V3::Seller::ResourceController`. Prepending puts our methods before every included concern, so `super` reaches the original.

```ruby
module ConnectMarket
  module SellerApiKeyAuthentication
    TOKEN_PREFIX = ConnectMarket::SellerApiKey::PREFIX # 'csk_'

    # Controllers a key may never reach: sign-in, the person's own account,
    # team and invitations. Keys are for catalogue, stock and orders.
    KEY_REFUSED_CONTROLLERS = %w[
      spree/api/v3/seller/auth
      spree/api/v3/seller/me
      spree/api/v3/seller/team
      spree/api/v3/seller/invitations
      spree/api/v3/seller/invitation_acceptances
      spree/api/v3/seller/password_resets
      spree/api/v3/seller/onboarding
    ].freeze
    …
  end
end
```

Before writing `KEY_REFUSED_CONTROLLERS`, list the real ones with `ls spree/api/app/controllers/spree/api/v3/seller/ spree/api/app/controllers/spree/api/v3/seller/invitations/`. Include nested invitation controllers by prefix match (`controller_path.start_with?('spree/api/v3/seller/invitations')`).

Methods (all `private` except where the original is public; `authenticate_user` and `require_authentication!` are public in the original, so keep them public):

1. `seller_api_key_token`: the bearer value if it starts with `TOKEN_PREFIX`, else nil. Parse `request.headers['Authorization']` with `split(' ', 2)` and a case-insensitive `Bearer` check (same as `oauth_bearer_value` in `admin_authentication.rb`). Memoize it.
2. `seller_api_key`: memoized `ConnectMarket::SellerApiKey.authenticate(seller_api_key_token)` when a token is present, else nil.
3. `seller_api_key_request?`: `seller_api_key_token.present?`.
4. `authenticate_user`:
   - not a key request → `super`;
   - key request with a valid key → `@current_user = seller_api_key.user`, and call `seller_api_key.touch_last_used!`;
   - key request with an invalid key → `@current_user = nil`. Never call `super` with a `csk_` token: the JWT decoder would log it.
5. `require_authentication!`:
   - if it is a key request and `KEY_REFUSED_CONTROLLERS` covers `controller_path`, render 403 with `render_error(code: Spree::Api::V3::ErrorHandler::ERROR_CODES[:access_denied], message: 'API keys cannot be used here.', status: :forbidden)` and return false;
   - otherwise `super`.

   Check the real constant path of `ErrorHandler` in the controllers (`grep -rn "ERROR_CODES\[:access_denied\]" spree/api/app/controllers | head -3`).
6. `resolve_current_seller`:
   - not a key request → `super`;
   - key request: return nil unless `seller_api_key`; then return `seller_api_key.seller` only if the `X-Spree-Seller-Id` header is blank or decodes to the same id (`Spree::Seller.decode_own_prefixed_id(header) == seller_api_key.seller_id`), else nil. Nil makes the original code answer 403.
7. `delegated_permission_keys`:
   - key request with a valid key → `seller_api_key.permission_keys`;
   - otherwise `super`.

   This narrows what the person's role holds down to the key's scopes. A key never grants more than its owner holds.
8. `rate_limit_bucket`:
   - key request → `"csk:#{Spree::ApiKey.compute_token_digest(seller_api_key_token)}"` (digest, never plaintext);
   - otherwise `super`.

Initializer:

```ruby
Rails.application.config.to_prepare do
  [Spree::Api::V3::Seller::BaseController, Spree::Api::V3::Seller::ResourceController].each do |klass|
    klass.prepend(ConnectMarket::SellerApiKeyAuthentication) unless klass.ancestors.include?(ConnectMarket::SellerApiKeyAuthentication)
  end
end
```

Make sure nothing assumes `ResourceController` inherits from `BaseController`: it does not (check with `grep -n "class ResourceController" spree/api/app/controllers/spree/api/v3/seller/resource_controller.rb`). That is why both are prepended.

## Step 3 — spec

`spec/requests/connect_market/seller_api_key_authentication_spec.rb`. Reuse the factories T01's spec uses: read `spec/models/connect_market/seller_api_key_spec.rb` for how a seller, a member user with a role and a key are built. Read `spree/api/spec/requests/spree/api/v3/seller/products_spec.rb` (or the closest one: `ls spree/api/spec/requests/spree/api/v3/seller/`) for how upstream sets up a seller user, a role and headers, and copy that setup.

Headers helper: `{ 'Authorization' => "Bearer #{token}", 'X-Spree-Seller-Id' => seller.prefixed_id }`.

Cases:
1. A valid key with scope `read_products` → `GET /api/v3/seller/products` → 200.
2. The same key → `POST /api/v3/seller/products` with a valid body → 403. The scope does not include writing.
3. A key with `write_products` scope, where the owner's role allows products → `POST /api/v3/seller/products` → 201 (or whatever upstream's create returns; check the upstream spec).
4. A revoked key → 401.
5. An expired key (`update_column(:expires_at, 1.minute.ago)`) → 401.
6. A key whose user was removed from the seller (delete their role assignment) → 401.
7. A valid key with `X-Spree-Seller-Id` of **another** seller (where the user also is a member) → 403.
8. A valid key with no `X-Spree-Seller-Id` header → 200 for `GET /api/v3/seller/products` (the key implies the seller). If upstream's `set_current_seller_context` still demands the header, accept 403 and say so in NOTES, then adjust the README example to always send the header.
9. A valid key → `GET /api/v3/seller/me` → 403. And `GET /api/v3/seller/team` (find the real route) → 403.
10. A JWT seller session still works: sign in the way the upstream seller spec does → `GET /api/v3/seller/products` → 200.
11. `last_used_at` is set after case 1.
12. `Authorization: Bearer csk_garbage` → 401, and the response body does not include `csk_garbage`.

Run `deploy/connect-market/server/script/vps-rspec.sh t07 spec/requests/connect_market/seller_api_key_authentication_spec.rb`, then the full suite with id `t07`.

## Checklist

- [ ] No file under `spree/` changed.
- [ ] Key requests act as the key owner, on the key's seller, narrowed to the key's scopes.
- [ ] A key can never reach auth, me, team, invitations, password resets or onboarding.
- [ ] Revoked, expired and orphaned keys get 401.
- [ ] JWT sessions are unchanged (case 10).
- [ ] Rate-limit bucket uses the digest.
- [ ] Spec passes; full suite passes.
