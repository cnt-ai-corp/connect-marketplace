# T11 — Seller panel: API keys and connection card

Read `README.md` in this folder first. T03 and T08 must be finished: the seller starter already registers our locales, and the endpoints `/api/v3/seller/connect/api_keys` and `/api/v3/seller/connect/api_key_scopes` exist.

## Goal

On the seller panel's Team page (`/sellers/<seller>/team`), below the members list, a card "API keys and integrations" lets the seller:
- see their keys (name, prefix, scopes, created, last used, status);
- create a key: name, scopes as checkboxes, optional expiry date. The token is shown **once**, in a dialog with a copy button and a warning;
- revoke a key, after a confirm dialog;
- copy ready-made connection snippets for the SDK and for MCP.

The card goes into the existing slot `seller.team.after`. No upstream file changes.

## You own these files

Create:
- `packages/seller-dashboard-starter/src/connect-market/api-keys-client.ts`
- `packages/seller-dashboard-starter/src/connect-market/api-keys-card.tsx`
- `packages/seller-dashboard-starter/src/connect-market/register.ts`
- `packages/dashboard/e2e/connect-market-seller-api-keys.spec.ts`. Read `packages/AGENTS.md` and an existing seller e2e spec, for example `packages/dashboard/e2e/seller-sign-in-providers.spec.ts`, first.

Edit:
- `packages/seller-dashboard-starter/src/plugins.ts`: add one line at the end, `import './connect-market/register'`.
- `deploy/connect-market/dashboard-brand/locales/en.json`: add the `connect_market.api_keys.*` keys (step 3). Add Russian copies of the same keys to the other files only if a `ru.json` exists there; it does not today, so English only.

## Forbidden

- Any file in `packages/seller-dashboard`, `packages/dashboard-core`, `packages/dashboard-ui`, `packages/seller-sdk`.
- Storing the token anywhere: not in localStorage, not in a query cache, not in logs. It lives only in component state until the dialog closes.

## Step 1 — read (do not edit)

- `packages/seller-dashboard/src/pages/team.tsx`: how the page uses cards, tables, dialogs, `useTranslation`, react-query and toasts. Copy its imports and visual style exactly. Line ~120 renders `<Slot name="seller.team.after" context={{ sellerId }} />`.
- `packages/dashboard-core/src/lib/slot-registry.ts`: `registerSlot(name, { id, component, position })`.
- `packages/seller-dashboard/src/api-client.ts`: `sellerClient()` returns the seller SDK client.
- `packages/seller-sdk/src/client.ts` and `seller-client.ts`: the client holds a private `request(method, path, options)` that adds `Authorization` and `X-Spree-Seller-Id` and refreshes tokens. The base path is `/api/v3/seller`.
- `packages/dashboard-plugin-example/src/client.ts`: the pattern for a thin typed client over `request`.
- `packages/seller-dashboard/src/index.ts`: what `@spree/seller-dashboard` re-exports (dashboard-core and dashboard-ui). Import UI components and `registerSlot` from `@spree/seller-dashboard`.

## Step 2 — client

`api-keys-client.ts`:

```ts
import { sellerClient } from '@spree/seller-dashboard'

type RequestFn = <T>(method: string, path: string, options?: { body?: unknown; params?: Record<string, unknown> }) => Promise<T>

// The seller SDK keeps `request` private; it still carries auth, the seller header and token refresh.
function request<T>(method: string, path: string, options?: { body?: unknown }) {
  return (sellerClient() as unknown as { request: RequestFn }).request<T>(method, path, options)
}

export interface SellerApiKey { id: string; name: string; token_prefix: string; scopes: string[]; created_by: string | null; created_at: string; last_used_at: string | null; expires_at: string | null; revoked_at: string | null; status: 'active' | 'expired' | 'revoked' }
export interface SellerApiKeyScope { key: string; label?: string; description?: string }

export const sellerApiKeysClient = {
  list: () => request<{ data: SellerApiKey[] }>('GET', '/connect/api_keys'),
  scopes: () => request<{ data: SellerApiKeyScope[] }>('GET', '/connect/api_key_scopes'),
  create: (body: { name: string; scopes: string[]; expires_at?: string }) =>
    request<{ data: SellerApiKey; token: string }>('POST', '/connect/api_keys', { body }),
  revoke: (id: string) => request<void>('DELETE', `/connect/api_keys/${encodeURIComponent(id)}`),
}
```

Check, by reading `createRequestFn` in `packages/sdk-core`, that `request` takes `body` (not `json`) and returns parsed JSON, and that an empty 204 does not throw. Adapt the names if needed.

## Step 3 — card

`api-keys-card.tsx` exports `ConnectMarketApiKeysCard({ sellerId }: { sellerId: string })`:
- react-query: `useQuery({ queryKey: ['connect-market', 'api-keys', sellerId], queryFn: sellerApiKeysClient.list })`, and the same for scopes.
- Table columns: Name, Key (`token_prefix…`), Scopes (comma list, truncated), Created, Last used ("never" when null), Status (badge), and a Revoke button for active keys.
- "Create key" button → dialog: name input (required, max 100), scope checkboxes from the scopes query (none checked by default), optional date input for expiry. Submit → `create` → close the form, then open the "Your new key" dialog showing the token in a monospace read-only field, a Copy button (`navigator.clipboard.writeText`) and the warning "Copy it now. You will not see it again." Closing the dialog clears the token from state, then invalidates the list query.
- Revoke → confirm dialog → `revoke` → invalidate.
- "Connect" section, static text with copy buttons. Substitute `SELLER_ID` = `sellerId` and `ORIGIN` = `window.location.origin`:
  ```
  # SDK (Node / browser)
  pnpm add @spree/seller-sdk@npm:@cnt-ai/market-seller-sdk
  import { createSellerClient } from '@spree/seller-sdk'
  const client = createSellerClient({ baseUrl: 'ORIGIN', jwtToken: process.env.CONNECT_MARKET_KEY, sellerId: 'SELLER_ID' })
  ```
  Check the real factory name and option names in `packages/seller-sdk/src/index.ts` and `client.ts`, and use them.
  ```
  # MCP (Claude Code)
  claude mcp add --transport http connect-market-seller ORIGIN/api/v3/seller/mcp --header "Authorization: Bearer $CONNECT_MARKET_KEY" --header "X-Spree-Seller-Id: SELLER_ID"
  ```
- All visible text goes through `t('connect_market.api_keys.<key>')`. Add every key to `deploy/connect-market/dashboard-brand/locales/en.json` under `connect_market.api_keys`. Dates use the same formatter `team.tsx` uses.
- Errors: show the API error message in a toast, as `team.tsx` does.

`register.ts`:

```ts
import { registerSlot } from '@spree/seller-dashboard'
import { ConnectMarketApiKeysCard } from './api-keys-card'

registerSlot<{ sellerId: string }>('seller.team.after', {
  id: 'connect-market-api-keys',
  component: ConnectMarketApiKeysCard,
  position: 100,
})
```

## Step 4 — checks

```bash
cd /Users/zurabmagomadov/projects/connect-marketplace
pnpm exec biome check --write packages/seller-dashboard-starter/src deploy/connect-market/dashboard-brand/locales/en.json
pnpm --filter @spree/seller-dashboard-starter exec tsc --noEmit -p .
VITE_SPREE_ENTERPRISE_PREVIEWS=false VITE_BASE_PATH=/sellers/ pnpm --dir packages/seller-dashboard-starter build
```

E2E (`packages/dashboard/e2e/connect-market-seller-api-keys.spec.ts`): follow the existing seller e2e setup (how it signs in a seller and mocks or uses the API). The spec must check that:
1. the Team page shows the card;
2. creating a key shows a token starting with `csk_` once;
3. after closing, the list shows the key as active and the token is not on the page;
4. revoke marks it revoked.

If the existing seller e2e specs mock the API with `page.route`, mock our four endpoints the same way. If they need a running server you cannot start, write the spec, run `pnpm exec playwright test --list` to prove it parses, and say so in NOTES.

## Checklist

- [ ] Card renders in `seller.team.after`; no upstream package changed.
- [ ] Create, show once, copy, revoke all work.
- [ ] Token never persisted.
- [ ] SDK and MCP snippets use the real factory names and this seller's id.
- [ ] tsc, biome and build pass; e2e spec written (and run, or listed).
