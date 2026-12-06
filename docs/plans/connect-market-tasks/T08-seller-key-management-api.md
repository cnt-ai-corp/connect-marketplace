# T08 — Endpoints for sellers to manage their API keys

Read `README.md` in this folder first. T01 must be finished. T07 may run at the same time; do not touch its files.

## Goal

A seller signed in to the seller panel (JWT session) can list, create and revoke the seller's API keys:

| Method | Path | Result |
| --- | --- | --- |
| GET | `/api/v3/seller/connect/api_keys` | `{ data: [key, …] }`, newest first, revoked ones included |
| POST | `/api/v3/seller/connect/api_keys` | 201, `{ data: key, token: "csk_…" }`; the token is shown only here, once |
| DELETE | `/api/v3/seller/connect/api_keys/:id` | 204; the key is revoked, not deleted |
| GET | `/api/v3/seller/connect/api_key_scopes` | `{ data: [{ key: "read_products", … }] }`: the scopes a key may hold |

A request made **with** an API key is refused (403). Keys cannot create keys.

## You own these files

Create:
- `deploy/connect-market/server/app/controllers/connect_market/seller_api_keys_controller.rb`
- `deploy/connect-market/server/app/controllers/connect_market/seller_api_key_scopes_controller.rb`
- `deploy/connect-market/server/app/serializers/connect_market/seller_api_key_serializer.rb`, only if the app has a serializers folder or upstream uses `Alba`. Otherwise use a private `serialize(key)` method in the controller.
- `deploy/connect-market/server/spec/requests/connect_market/seller_api_keys_spec.rb`

Edit:
- `deploy/connect-market/server/config/routes.rb`: add the routes (step 3). Add only these lines.

## Forbidden

- Anything under `spree/` or `packages/`.
- Returning `token_digest`, or the plaintext token anywhere except the create response.
- Integer ids in responses or paths. Use `key.prefixed_id` (`skey_…`), and look keys up with `ConnectMarket::SellerApiKey.find_by_prefix_id`.

## Step 1 — read (do not edit)

- `spree/api/app/controllers/spree/api/v3/seller/team_controller.rb`: a seller controller built on `Seller::BaseController` with `scoped_resource :seller_profile`. Copy its structure: authentication, current seller and permission gating come for free.
- `spree/core/lib/spree/core/permission_configuration.rb`: `grantable_keys(:seller)` and `entries(audience:)`.
- T07's module `deploy/connect-market/server/app/controllers/concerns/connect_market/seller_api_key_authentication.rb`, if it exists already. If it does, your controller inherits its methods, including `seller_api_key_request?`.

## Step 2 — controllers

`ConnectMarket::SellerApiKeysController < Spree::Api::V3::Seller::BaseController`:

- `scoped_resource :seller_profile`. Reading and writing keys needs the seller-profile permission, the same as the team page.
- `before_action :refuse_api_keys`: if the `Authorization` bearer value starts with `csk_`, render 403 (`render_error(code: …[:access_denied], message: 'API keys cannot manage API keys.', status: :forbidden)`). Implement the check locally (`request.headers['Authorization'].to_s.split(' ', 2).last.to_s.start_with?('csk_')`); do not depend on T07.
- `index`: `ConnectMarket::SellerApiKey.where(seller: current_seller).order(created_at: :desc).limit(100)`.
- `create`:
  - params `name` (String, required), `scopes` (Array of Strings, required), `expires_at` (ISO 8601, optional);
  - build with `seller: current_seller, user: current_user`;
  - on success render 201 `{ data: serialize(key), token: key.plaintext_token }`;
  - on validation failure render 422 with the model errors, in the same shape upstream uses. Find it: `grep -rn "render_validation_error\|render_errors" spree/api/app/controllers/concerns | head`.
- `destroy`:
  - `key = ConnectMarket::SellerApiKey.where(seller: current_seller).find_by_prefix_id(params[:id])`;
  - 404 if nil (use upstream's not-found renderer: `grep -rn "def render_not_found\|record_not_found" spree/api/app/controllers/concerns | head`);
  - otherwise `key.revoke!(by: current_user)` and `head :no_content`.
- `serialize(key)` returns exactly:
  ```ruby
  {
    id: key.prefixed_id,
    name: key.name,
    token_prefix: key.token_prefix,
    scopes: key.scopes,
    created_by: key.user&.prefixed_id,
    created_at: key.created_at&.iso8601,
    last_used_at: key.last_used_at&.iso8601,
    expires_at: key.expires_at&.iso8601,
    revoked_at: key.revoked_at&.iso8601,
    status: key.revoked_at ? 'revoked' : (key.expires_at&.past? ? 'expired' : 'active')
  }
  ```

`ConnectMarket::SellerApiKeyScopesController < Spree::Api::V3::Seller::BaseController`:
- the same `scoped_resource :seller_profile` and `refuse_api_keys`;
- `index` renders `{ data: Spree.permissions.entries(audience: :seller).map { |e| … } }`. Read the `Entry` struct first and output `key`, `label` and `description` if they exist, otherwise just `key`. Only keys contained in `grantable_keys(:seller)`.

If `scoped_resource` raises for a controller outside the `Spree::Api::V3::Seller` namespace, report it, and instead gate with the same permission check `TeamController` performs (read `scoped_authorization.rb`, `scoped_resource` and its `before_action`).

## Step 3 — routes

In `config/routes.rb`, add (inside the existing `Rails.application.routes.draw`, before the Spree mount if order matters, which you must check by reading the file):

```ruby
scope '/api/v3/seller/connect', module: 'connect_market', defaults: { format: :json } do
  get 'api_keys', to: 'seller_api_keys#index'
  post 'api_keys', to: 'seller_api_keys#create'
  delete 'api_keys/:id', to: 'seller_api_keys#destroy'
  get 'api_key_scopes', to: 'seller_api_key_scopes#index'
end
```

Verify with `bin/rails routes -g connect` on the VPS runner, or by the request spec passing.

## Step 4 — spec

Set up a seller, a member with the seller's default role, and a JWT seller session the way the upstream seller request specs do (`ls spree/api/spec/requests/spree/api/v3/seller/`, read `team_spec.rb` or the closest one).

Cases:
1. GET index with a JWT → 200, the list shows only this seller's keys (create one for another seller and check it is absent), and no item has `token` or `token_digest`.
2. POST create with `name: 'Shop sync'` and `scopes: ['read_products']` → 201. `token` starts with `csk_`. `data.id` starts with `skey_`. `data.status` is `active`.
3. POST create with `scopes: ['manage_everything']` → 422.
4. POST create with no name → 422.
5. DELETE → 204. A following GET shows `status: 'revoked'`. The key no longer authenticates (`ConnectMarket::SellerApiKey.authenticate(token)` is nil).
6. DELETE another seller's key id → 404.
7. Any endpoint with `Authorization: Bearer <a csk_ token>` and the seller header → 403.
8. A member whose role lacks the seller-profile permission → 403. If the default role always has it, build a role without it the way upstream specs do. If that is too hard, skip and say so.
9. GET api_key_scopes → 200, a non-empty list, includes `read_products`.
10. No request → 401.

Run `deploy/connect-market/server/script/vps-rspec.sh t08 spec/requests/connect_market/seller_api_keys_spec.rb`, then the full suite with id `t08`.

## Checklist

- [ ] Endpoints work with a JWT seller session and are refused for API keys.
- [ ] Only the current seller's keys are visible or revocable.
- [ ] Plaintext token only in the create response; never the digest.
- [ ] Prefixed ids only.
- [ ] Revoke keeps the row.
- [ ] Spec passes; full suite passes.
- [ ] Only the listed files changed.
