# T23 — Buyers see and revoke their connected AI apps

Read `README.md` in this folder first. T13, T14 and T15 are finished.

## Goal

A buyer who approved an AI app (T13 consent, T15 page) can see it in their account and revoke it. Revoking ends every access and refresh token and every unused code that this customer gave that app, at once. Every OAuth guide promises revocation; today buyers have none.

T23 has two parts with one fixed API contract. **T23a** (Rails) and **T23b** (storefront) run in parallel. Each part touches only its own files.

## API contract (both parts follow it exactly)

Both endpoints need the shopper's own session: the publishable key in `X-Spree-Api-Key` and the customer JWT in `Authorization: Bearer`. Without a signed-in customer: 401 with the usual Store API error body. A buyer OAuth token (T14) must also get 403 here: an AI app must never list or revoke apps.

`GET /api/v3/store/connect/agent_apps`

```json
{
  "data": [
    {
      "id": "oauthapp_86Rf07xd4z",
      "name": "Claude (buyers)",
      "scopes": ["shop"],
      "connected_at": "2026-12-07T10:00:00Z",
      "last_used_at": "2026-12-07T11:30:00Z"
    }
  ]
}
```

- One entry per OAuth application that has at least one **active** (not revoked, not expired) access token whose `resource_owner` is this customer and whose resource is the buyer resource (`Spree::Api::Oauth.resources[:store]`). Refresh tokens count if they are not revoked.
- Only applications of `current_store`.
- `id` is the application's prefixed id. `connected_at` is the earliest active token's `created_at`, and `last_used_at` is the newest active token's `created_at`. Times are ISO 8601 UTC strings; either one may be `null`.
- Ordered by `connected_at`, newest first.

`DELETE /api/v3/store/connect/agent_apps/:id`

- `:id` is the application's prefixed id. If the app is unknown, belongs to another store, or has no tokens for this customer: 404 with the usual error body.
- Revokes (`revoked_at = now`) every access token of that application owned by this customer, including refresh tokens, and every access grant (code) of that application owned by this customer. Tokens of other customers and of other resources stay untouched.
- Returns 204 with no body.

## T23a — Rails (agent 1)

### You own these files

Create:
- `deploy/connect-market/server/app/controllers/connect_market/buyer_agent_apps_controller.rb`
- `deploy/connect-market/server/spec/requests/connect_market/buyer_agent_apps_spec.rb`

Edit:
- `deploy/connect-market/server/config/routes.rb`: add, inside a new `scope '/api/v3/store/connect', module: 'connect_market', defaults: { format: :json }` block next to the buyer OAuth block, `get 'agent_apps', to: 'buyer_agent_apps#index'` and `delete 'agent_apps/:id', to: 'buyer_agent_apps#destroy'`.

### Forbidden

Anything under `spree/` or `packages/`. Any other file. Git commands that write.

### Steps

1. Read `app/controllers/connect_market/buyer_oauth_authorizations_controller.rb`. Copy its `require_signed_in_customer!` and inherit from the same base class (`Spree::Api::V3::Store::BaseController`).
2. Read `app/controllers/concerns/connect_market/store_buyer_token_authentication.rb` (T14). Find how it tells a buyer OAuth token from a JWT session. Add this controller to its refused list or refuse buyer tokens in this controller with 403; pick the way T14's code already supports, and say which in NOTES.
3. Read `spree/core/app/models/spree/oauth_access_token.rb`, `oauth_access_grant.rb` and `oauth_application.rb` (do not edit) for the column names: `resource_owner_id`, `resource_owner_type`, `resource`, `revoked_at`, `expires_in`, `application_id`. Use Doorkeeper's own scopes where they exist (for example `revoked_at: nil`), and compute "expired" as `created_at + expires_in < now` when `expires_in` is set.
4. Find applications through `current_store.oauth_applications` so another store's app gives 404. Find the app by prefixed id with the model's own lookup (`find_by_prefix_id` or whatever `has_prefix_id` provides; check the gem).
5. Revoke in one transaction with `update_all(revoked_at: Time.current)`.
6. Add `Cache-Control: private, no-store` to both responses.

### Spec cases

Reuse the setup of `spec/requests/connect_market/buyer_oauth_spec.rb` and `store_buyer_token_authentication_spec.rb`.

1. No JWT (publishable key only) → 401 on both endpoints.
2. Customer A with a live token for app X → GET lists X once, with `id` starting `oauthapp_`, `scopes == ["shop"]`.
3. Customer A's revoked or expired tokens only → app not listed.
4. Customer B's tokens → not in A's list.
5. A token for the admin resource owned by A → not listed.
6. DELETE X as A → 204; A's access token, refresh token and an unused grant for X are revoked; B's token for X is still active; a request to `/api/v3/store/mcp` with A's revoked token gets 401.
7. DELETE with an unknown id, another store's app, or an app A never connected → 404.
8. A buyer OAuth token (not a JWT) in `Authorization` → 403 on both endpoints.

Run `deploy/connect-market/server/script/vps-rspec.sh t23 spec/requests/connect_market/buyer_agent_apps_spec.rb`. Do not run the full suite.

### Checklist

- [ ] Both endpoints follow the contract exactly.
- [ ] Only this customer's tokens for this store and the buyer resource are listed or revoked.
- [ ] Buyer OAuth tokens get 403.
- [ ] Spec passes.

## T23b — Storefront (agent 2)

Repository: `/Users/zurabmagomadov/projects/connect-market-storefront`.

### You own these files

Create:
- `src/app/[country]/[locale]/(storefront)/account/(authenticated)/agents/page.tsx`
- `src/app/[country]/[locale]/(storefront)/account/(authenticated)/agents/actions.ts`
- `src/app/[country]/[locale]/(storefront)/account/(authenticated)/agents/ConnectedAppsList.tsx`
- `src/lib/connect-market/connected-apps.ts`
- `src/lib/connect-market/__tests__/connected-apps.test.ts`

Edit:
- `messages/{ru,en,de,es,fr,pl}.json`: add keys under the existing `agentConsent` namespace or a new `connectedApps` namespace (de/es/fr/pl use the English text).
- The account navigation component, only to add one link "AI-приложения" / "AI apps" to `/account/agents`. Find it with `grep -rn "account/orders" src/components src/app | head`; edit only that one list.
- `CONNECT_MARKET.md`: one paragraph under "Buyer AI apps" about the page.

### Forbidden

Any other file. `package.json`. Git commands that write. Spree wording visible to users.

### Steps

1. Read `src/lib/connect-market/agent-consent.ts` (T15) and copy how it reads config and sends `X-Spree-Api-Key` and `Authorization: Bearer` with the session JWT. Use the same helpers.
2. `connected-apps.ts`: `listConnectedApps()` calls the GET endpoint; `revokeConnectedApp(id)` calls DELETE. Validate that `id` matches `/^oauthapp_[A-Za-z0-9]+$/` before calling; otherwise throw without a request.
3. `page.tsx`: server component that lists apps: name, "Подключено" date, "Последнее использование" date, and a "Отключить" button per app. Empty state: "Вы ещё не подключали AI-приложения." with a link to the buyer MCP guide text in CONNECT_MARKET.md (plain text is fine, no external link required).
4. `actions.ts`: a server action that calls `revokeConnectedApp` and revalidates the page. Ask for confirmation in the client component (`ConnectedAppsList.tsx`) with the design system's dialog if the account pages use one; otherwise a second "Точно отключить?" button state. Never `window.confirm`.
5. Dates are formatted with the locale's `Intl.DateTimeFormat`.
6. Tests (`connected-apps.test.ts`): mock `fetch`; list maps the JSON; revoke sends DELETE to the right URL with both headers; a bad id throws without calling `fetch`; a 404 or 401 surfaces as an error the page can show.

### Checks

`pnpm lint`, `pnpm exec tsc --noEmit`, `pnpm check:locales`, `pnpm test`. All must pass.

### Checklist

- [ ] Page under the authenticated account layout, linked from account navigation.
- [ ] List and revoke follow the contract; ids validated.
- [ ] Russian and English copy; locales check passes.
- [ ] lint, tsc, locales and tests pass.
