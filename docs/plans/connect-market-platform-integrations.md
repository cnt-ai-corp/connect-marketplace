# Connect Market: seller integrations, MCP, own SDK packages and brand

**Status:** Shipped — release `market-v2026.12.07` (2026-12-07). Tasks T01–T23 in `docs/plans/connect-market-tasks/` are done. Open: support address placeholder, Connect ID redirect URIs for outside storefronts, no dynamic client registration.
**Target:** Connect Market (fork of Spree 6.1.0.dev)
**Depends on:** `connect-market-connect-id-sign-in.md`
**Author:** Claude (Connect Market), decisions by the owner
**Last updated:** 2026-12-07
**Tracking:** Linear — · GitHub —

## Summary

Connect Market is a closed, branded marketplace at https://market.cnt.me. This plan adds four things:

1. **Seller integrations.** A seller manages their own catalog and orders from their own website or server, using a seller API key and our seller SDK.
2. **MCP for AI agents.** Staff already have an MCP server (`/api/v3/admin/mcp`). We make it usable with Connect ID sign-in, and add a seller MCP (`/api/v3/seller/mcp`) that acts only for one seller.
3. **Our own npm packages.** We stop installing `@spree/*` from npm. We publish our builds of the same packages to npmjs under `@cnt-ai`.
4. **Our brand.** No user-visible mention of Spree, "open source", spreecommerce.org or the upstream GitHub. Everything says Connect Market.

Every piece is an extension: new files in `deploy/connect-market/`, host-app overrides and publish-time renames. That keeps merges from upstream spree/spree cheap.

## Research summary

Full reports are in the session transcript. These are the conclusions.

- **Seller API.** `/api/v3/seller/*` covers products (variants, prices and stock are nested in the product body), media via `POST /files` and then `products.media[]`, CSV imports, stock locations, orders, fulfillments, returns, delivery methods, package types, policies and payouts. Auth is a seller JWT (`aud: seller_api`) plus the `X-Spree-Seller-Id` header. Upstream deliberately has no seller keys: `docs/plans/6.0-multi-vendor-marketplace.md:746` lists "seller-bound secret API keys" as "later, not 6.0, safe only on this branch".
- **Reusing `spree_api_keys` is a privilege escalation.** Any active `secret` row is accepted by the Admin API as a store-wide key (`can :manage, :all`). Seller keys must live in a table of our own and use a prefix the Admin API never accepts.
- **A key with no user fails open.** `ScopedAuthorization#authorize_staff_permission!` returns early when `current_user` is nil, and imports and invitations require a user. So every seller key belongs to a person: a member of that seller. The key can only narrow what that person holds.
- **Seller SDK needs no change for keys.** `createSellerClient({ baseUrl, jwtToken: 'csk_…', sellerId })` sends `Authorization: Bearer csk_…` and `X-Spree-Seller-Id`.
- **Staff MCP works today, with two gaps:**
  - no dynamic client registration, so a client is registered first in Settings → AI agents;
  - if the person is not signed in, the Connect ID login drops the OAuth request, because the SPA keeps no return path and the SSO callback always lands on the dashboard root.
- **Seller MCP does not exist.** `docs/plans/6.1-store-mcp-server.md` gives the pattern: a second endpoint (not a mode), one registry per surface, tools that call the surface's own API through `Spree::AgentTools::ApiDispatch`, and `Spree::Mcp::ToolAdapter` reused.
- **npm.**
  - The Docker image already builds the dashboards from the workspace. Only the storefront installs `@spree/sdk` (and `@spree/cli` for e2e) from npm.
  - Rename at publish time only: keep `@spree/*` names in source and in built files, publish as `@cnt-ai/x`, and point internal dependencies at our packages with npm aliases (`"@spree/core": "npm:@cnt-ai/market-core@6.0.700"`). Consumers alias too: `"@spree/sdk": "npm:@cnt-ai/market-sdk@^6.0.700"`.
  - Version scheme `major.minor.(upstreamPatch*100+n)`, so upstream 6.0.7 becomes 6.0.700, 6.0.701 and so on. A prerelease suffix would sort below 6.0.7 and break existing ranges.
- **Brand.**
  - Spree text lives mostly in the storefront (footer, hero, logo, OG image, favicon) and the dashboards: titles, favicons, login artwork, docs, community and feedback links, update notices, enterprise upsell, and 59 locale keys.
  - Emails and the OAuth consent page already take everything from store settings.
  - The MCP server name, title and instructions, the API discovery name and some API error texts are Ruby strings that we override from the host app.

## Key Decisions (do not deviate without discussion)

1. **Seller keys are ours.**
   - Table `connect_seller_api_keys`, model `ConnectMarket::SellerApiKey`, prefix `csk_`. Only an HMAC digest is stored, through `Spree::ApiKey.compute_token_digest`; the plaintext is shown once.
   - Never write seller keys to `spree_api_keys`.
2. **A seller key belongs to a person and a seller.**
   - It authenticates as that person on that seller only, with `granted scopes ∩ the person's seller role`.
   - If the person leaves the seller, is deactivated, or the key is revoked or expired, the key stops working.
   - Scopes come from `Spree.permissions.grantable_keys(:seller)`.
3. **Keys go only in `Authorization: Bearer csk_…`**, never in `X-Spree-Api-Key`: rate-limit buckets would write that header's value into the cache.
4. **Seller keys work only on `/api/v3/seller/*` and `/api/v3/seller/mcp`.** The Admin and Store APIs never accept them.
5. **Seller MCP is a separate endpoint**, `POST /api/v3/seller/mcp`, with its own tool registry (`audience: :seller`). Tools call the Seller API in-process and forward the caller's own `Authorization: Bearer csk_…` and `X-Spree-Seller-Id`. No JWT is minted, so the key's scope narrowing (T07) stays the single check, and the Seller API does all authorization and tenancy.
   - Phase 1 authentication is the seller key in a bearer header.
   - OAuth for claude.ai or ChatGPT connectors comes later, with Connect ID as the authorization server.
6. **Staff MCP stays upstream's.** We only fix the sign-in return path, with Rails-side code in our app, and rebrand its strings.
7. **npm.**
   - Publish under `@cnt-ai` from a fork-only workflow `connect-publish.yml`, using `pnpm pack` and then a manifest rewrite. Source names stay `@spree/*`.
   - Phase 1 publishes `core`, `sdk`, `admin-sdk` and `seller-sdk`: the storefront, sellers and integrations need only these. The dashboard packages are built from the workspace into our image, so nobody installs them from npm. They come in phase 2, together with CLI and create-app.
   - Never publish sdk-core, the starters or the example plugin.
   - `LICENSE` files stay in every package (MIT requires it). Rails keeps its BSD-3 `LICENSE`. Neither is user-visible.
8. **Brand by override.**
   - **Store data:** store settings, set by a rake task.
   - **Dashboards:** a brand folder `deploy/connect-market/brand/` (assets) and `deploy/connect-market/dashboard-brand/` (locale overrides and a Vite plugin), wired in with one line per starter.
   - **Rails strings:** a host initializer and host locales.
   - **Storefront:** edits only in the fork-only `ru.json`, the upstream-marked "demo-only" blocks, and the asset files replaced at the same paths.
9. **Delivery model.**
   - Each task in `docs/plans/connect-market-tasks/` is written for a small model (Haiku) and is self-contained.
   - Agents never commit; the orchestrator reviews, runs the specs and commits.
   - Each agent writes only the files its task lists.

## Design Details

### 1. Seller API keys

**Data**
- Table `connect_seller_api_keys`:
  - `seller_id` (FK `spree_sellers`), `user_id` (FK `spree_admin_users`), `name`;
  - `token_prefix` (first 12 characters), `token_digest` (unique), `scopes` (jsonb);
  - `last_used_at`, `expires_at`, `revoked_at`, `revoked_by_id`, timestamps.

**Authentication (T07)**
- Module `ConnectMarket::SellerApiKeyAuthentication`, prepended to `Spree::Api::V3::Seller::BaseController` and `Spree::Api::V3::Seller::ResourceController` from `config.to_prepare`.
- It overrides these methods:
  - `authenticate_user`: a `csk_` token resolves to the key's user;
  - `resolve_current_seller`: always the key's seller, and a different `X-Spree-Seller-Id` gives 403;
  - `admin_oauth_token`: returns an object whose `#scopes` are the key's scopes, so `ScopedAuthorization#delegated_permission_keys` narrows;
  - `rate_limit_bucket`: `csk:<digest>`.
- `/me` and `auth/*` refuse keys.
- Exports with `:all` scope are refused for key requests.

**Management API (T08)**
- `GET/POST /api/v3/seller/connect/api_keys` and `DELETE /api/v3/seller/connect/api_keys/:id`.
- Only for a signed-in seller session (JWT), never with a key. Needs the seller permission `write_seller_profile`.
- Returns prefixed IDs. The plaintext token appears once, in the create response.

**Seller UI (T11)**
- A card in the seller panel's `seller.team.after` slot to list, create and revoke keys.
- The same card shows how to connect the SDK and MCP.

### 2. Seller MCP (T10)

- Route `POST /api/v3/seller/mcp`, controller `ConnectMarket::SellerMcpController < ActionController::API`.
  - Authenticates the `csk_` key.
  - Builds a `Spree::AgentTools::Context` with `Spree::Ability.new(user, store:, resource: seller)` and the key's scopes.
  - Forwards the caller's `Authorization` (the `csk_` key) and `X-Spree-Seller-Id` on every inner dispatch. No token is minted.
- Registry `ConnectMarket.seller_agent_tools = Spree::AgentTools::Registry.new(audience: :seller)`.
- Tools (`audience :seller`, each calls `/api/v3/seller/...` through `ConnectMarket::SellerApiDispatch`, which also forwards `X-Spree-Seller-Id`):
  - Read: `list_products`, `get_product`, `list_orders`, `get_order`, `list_stock_locations`.
  - Write: `create_product`, `update_product`, `set_product_status`, `fulfill_order`.
- Server builder `ConnectMarket::SellerMcp::Server.for(context)`: name `connect-market-seller`, title `"<seller name> (Connect Market seller)"`, Russian and English instructions, `Spree::Mcp::ToolAdapter` reused.

### 3. Staff MCP sign-in fix (T06)

- `/oauth/authorize` stores the consent URL it redirects to in a short-lived signed cookie, `cm_admin_return_to` (path `/`, 10 minutes, `httponly`).
- A prepend on the admin SSO callback's `redirect_to_dashboard` sends the browser to that URL when the cookie is present and its value is under `/dashboard/`, then deletes the cookie.
- Result: start the MCP connection, sign in with Connect ID, and the browser lands back on the consent screen.

### 4. npm packages (T05, T09)

- `scripts/connect-publish.mjs` and `.github/workflows/connect-publish.yml`, run manually or on a `packages-v*` tag. For each package in order, the script:
  1. builds it;
  2. runs `pnpm pack`;
  3. rewrites the manifest: name, alias dependencies, `repository`, drops `prepack`/`prepublishOnly`;
  4. runs `npm publish --access public` with `NPM_TOKEN`, skipping versions that already exist.
- The version is computed from the package's own version: patch × 100 + `CONNECT_PATCH` (default 0).
- **Verification:** install the packed tarballs into a scratch project outside the workspace and type-check an import of each SDK.
- **Storefront (T09):** `"@spree/sdk": "npm:@cnt-ai/market-sdk@^6.0.700"`, `"@spree/cli": "npm:@cnt-ai/market-cli@…"` (or drop the CLI and use the API), `npx @spree/cli` changed to `pnpm exec spree`, lockfile regenerated.

### 5. Brand (T02, T03, T04)

**Assets** (done) in `deploy/connect-market/brand/`:
- `mark.svg`, `logo.svg`, `favicon.svg`, `favicon.ico`;
- `favicon-{16,32,48,180,192,512}.png`;
- `logo-dark-text.png`, `logo-light-text.png`, `social-image.png`.

**Rails (T02)**
- `config/initializers/connect_market_branding.rb` prepends to:
  - `Spree::Mcp::Server` (name, title, instructions);
  - `Spree::Api::V3::Admin::McpController#refuse_unauthenticated` (message);
  - `DiscoveryController` (name);
  - the docs URL in the OAuth protected-resource metadata.
- `config/locales/connect_market.{en,ru}.yml` for API error texts that name Spree.
- `public/404.html`, `422.html` and `500.html` in Russian with the brand.
- Rake task `connect_market:brand` sets the store's name, SEO title, meta description, logo, mailer logo and mail-from address.
- `SPREE_UPDATE_CHECK_DISABLED=true` in compose.

**Dashboards (T03)**
- `deploy/connect-market/dashboard-brand/`: locale override JSON for every shipped locale (en, de, es, fr, pl, ar, ja, vi, zh-CN) for the 59 keys, and `vite-plugin.mjs`, which:
  - rewrites `<title>`;
  - injects favicon links;
  - serves the favicons;
  - swaps `dashboard-core/src/lib/docs.ts`, `dashboard/src/lib/feedback-link.ts` and the login artwork through `resolveId`.
- Each starter's `vite.config.ts` gets one import and one plugin entry.
- `plugins.ts` registers the locale bundles.
- The Dockerfile copies the brand folders and sets `VITE_SPREE_ENTERPRISE_PREVIEWS=false`.

**Storefront (T04)**
- Replace `public/spree.png`, `public/social-image.webp` and `src/app/favicon.ico` with our assets.
- Rewrite the demo-only footer and hero blocks to Connect Market copy without external links.
- Change the fallback store name to `Connect Market` and update its 3 tests.
- Rewrite the Spree and open-source sentences in `ru.json` and `en.json` (`footer.*`, `home.*`).

## Migration Path

| Wave | Tasks | Notes |
|---|---|---|
| 1 | T01, T02, T03, T04, T05, T06 | Run in parallel; no shared files |
| 2 | T07, T08 | After T01 |
| 2 | T09 | After T05 has published |
| 3 | T10 | After T07 |
| 3 | T11 | After T08 |
| 3 | T12 | Integration guide; after T07 and T10 |

After each wave the orchestrator reviews, runs `script/vps-rspec.sh` and the JS checks, commits to `main`, and the release workflow deploys.

## Addendum: buyer MCP, staff MCP and developer guides

Added 2026-12-07 after the user asked for MCP for buyers and staff, developer guides for outside sites, and one final release. The research behind it is in `connect-market-mcp-research.md` (Cloudflare Code Mode, Workers OAuth Provider, GitHub toolsets).

### Decisions

10. **One MCP server per audience, not one unified server.**

    | Audience | Endpoint | Credential |
    | --- | --- | --- |
    | Staff | `POST /api/v3/admin/mcp` (exists) | OAuth, resource `/api/v3/admin` |
    | Seller | `POST /api/v3/seller/mcp` (T10) | Seller key `csk_` plus `X-Spree-Seller-Id` |
    | Buyer | `POST /api/v3/store/mcp` (new) | OAuth, resource `/api/v3/store` |

    Reasons:
    - **Least privilege.** Each connection carries exactly one role's authority. A buyer agent can never reach a staff tool, even through a bug in tool filtering, because the endpoint never loads staff tools.
    - **No cross-role escalation.** Each audience has its own token audience (RFC 8707 resource) and its own owner check. A staff token is refused on the buyer endpoint, and the other way round.
    - **Separate consent.** The person approves "act as a buyer" in the storefront and "act as staff" in the dashboard, with different wording and different scopes.
    - **Context.** Each server lists at most 12 tools by default. One unified server would list all three sets, or would need a role switch that is itself a privilege boundary inside one token.
    - **Same pattern as Cloudflare.** Cloudflare keeps one main server per product family. GitHub keeps one server with toolsets: we use toolsets *within* each audience.
11. **A person with all three roles adds up to three servers**, each named for its role: `connect-market-staff`, `connect-market-seller-<shop>` and `connect-market-shop`. They add only the ones they need; the guides say so.
12. **A seller member with several sellers** adds one seller server per seller. Each key belongs to exactly one seller (T01), and the server name carries the shop. This keeps a mistaken write on the wrong shop impossible within a connection.
13. **No model-written code runs on our servers.** Cloudflare's server-side Code Mode needs a V8 sandbox, and Rails has none. We keep the staff pattern instead:
    - generic describe, search and get tools;
    - operation tools resolved lazily;
    - small toolsets.

    If an audience grows past about 40 tools, add `search_operations` and `call_operation` over the OpenAPI document. This is a JSON call, not code.
14. **Toolsets and read-only on every server.**
    - The MCP URL accepts `?toolsets=a,b`, or the header `X-Connect-Toolsets: a,b`.
    - `?read_only=1` lists only non-mutating tools.
    - Unknown toolset names are ignored.
    - Default toolsets: staff, the upstream default; seller, `catalog,orders`; buyer, `catalog,cart,orders`.
    - Filtering only hides tools. Authority always comes from the credential's scopes.
15. **Buyer authentication is OAuth with a customer audience, not personal keys.** Reasons:
    - Buyers connect from consumer apps (claude.ai, Claude Desktop, ChatGPT). These accept OAuth connectors and not custom headers.
    - A pasted long-lived key is the riskiest thing to ask a consumer to handle.
    - Spree's Doorkeeper set-up already records the resource owner polymorphically, "a customer when a storefront client needs one", and resources register per key. So the whole feature is additive, from our app.
    - Consent is a storefront page: the buyer signs in with Connect ID there, then approves.
16. **The Store API accepts buyer OAuth tokens directly.** Buyer MCP tools forward the caller's own bearer, as T10 does, and no JWT is minted.
    - A prepended module on the Store API base controller resolves a Doorkeeper token whose audience is `/api/v3/store` and whose owner is a customer.
    - The publishable key header still comes from the store, added server-side.
    - Account-destroying endpoints are refused for OAuth tokens: profile update, data requests and erasure, password, payment methods.
17. **Scope `shop`.** Buyer tokens carry one scope, `shop`, added to Doorkeeper's optional scopes from our app. Finer buyer scopes (for example `orders:read` only) are a later phase.
18. **Payment stays with the person.** The buyer MCP prepares the cart (items, address, delivery method) and returns a storefront checkout link. It never creates payments and never sees card data.
19. **Pre-registered public OAuth clients.** A rake task registers, idempotently, these clients for both the staff and buyer audiences:
    - **Claude Code:** `http://localhost:<port>/callback` loopback;
    - **Claude (claude.ai and Desktop):** `https://claude.ai/api/mcp/auth_callback`;
    - **Cursor:** `cursor://anysphere.cursor-retrieval/oauth/user-mcp/callback`.
    
    Their client IDs are published in the guides. Check each client's current callback URL when the task runs and record the source. DCR and CIMD are open questions.
20. **Staff MCP brand.** T02 rebrands the server name, the instructions and the 401 message. Tool descriptions also say "Spree fields", so a prepend on `Spree::Mcp::ToolAdapter.build` passes titles and descriptions through `ConnectMarket::Branding.rebrand`. Tool names never change.
21. **Guides live in `deploy/connect-market/docs/`, in Russian, one per audience, plus an index.** Each has the same sections:
    - what it gives you;
    - setup for Claude Code, Claude Desktop / claude.ai, Cursor and generic HTTP;
    - sign-in or keys;
    - scopes and toolsets;
    - revoking access;
    - troubleshooting;
    - security.
    
    Developer guides cover:
    - a custom storefront with `@cnt-ai/market-sdk`;
    - seller integrations (T12);
    - back-office automation with `@cnt-ai/market-admin-sdk`.
    
    Each has a runnable example.
22. **One release at the end.** After all waves: an integration review, the full spec suite, the storefront checks, then one `connect-deploy` release that ships everything. The orchestrator runs it, not a Haiku agent.

### Design: buyer OAuth flow

1. The client calls `POST /api/v3/store/mcp` with no token.
   - The response is 401 with `WWW-Authenticate: Bearer resource_metadata="<origin>/api/v3/oauth/protected-resource/store"`.
   - That document lists `scopes_supported: ["shop"]`. This needs a metadata override for the `store` key.
2. The client opens `/oauth/authorize?...&resource=<origin>/api/v3/store`.
   - Our prepend on `Spree::Api::V3::Oauth::AuthorizationsController#consent_url` detects the store resource and redirects to the storefront page `/<country>/<locale>/account/agents/authorize?<same params>`.
   - Staff requests still go to the dashboard.
3. The storefront page:
   - if the buyer is not signed in, it sends them to Connect ID sign-in with `return_to` set back to itself;
   - it calls `GET /api/v3/store/connect/oauth/authorization?<params>` with the customer's session and shows the client name, the scope and the redirect host;
   - **Allow** calls `POST` and **Deny** calls `DELETE` on the same path;
   - both return `{ redirect_uri }`, and the page navigates there.
4. The Rails consent controller (our app) mirrors the admin one:
   - it builds `Doorkeeper::OAuth::PreAuthorization` with the current customer as resource owner, scope `shop` and resource `/api/v3/store`;
   - it accepts only clients flagged for buyers (an allow-list of client UIDs in `CONNECT_BUYER_OAUTH_CLIENT_IDS`).
5. The token is exchanged at `/oauth/token` (unchanged). The buyer MCP endpoint:
   - verifies the bearer with `Spree::OauthAccessToken.by_token` and checks the audience, `accessible?`, and that the owner `is_a?(Spree.user_class)`;
   - builds a tool context and dispatches to `/api/v3/store/...` in-process, forwarding `Authorization` plus the store's publishable key.

### Waves (addendum)

| Wave | Tasks | Notes |
| --- | --- | --- |
| 4 | T13, T17, T20, T21 | T13 after T06; T17 after T02, T03 and T06; T20 and T21 need only the published packages |
| 5 | T14, T15 | After T13 |
| 6 | T16 | After T14 and T10 (shares the toolset helper) |
| 7 | T18, T19 | MCP connection guides; after T10, T16 and T17. Developer guide index; after T12, T20 and T21 |
| 8 | T22 | Orchestrator only: integration review, full specs, one release |

## Constraints on Current Work

- New Connect Market code goes in `deploy/connect-market/**`, `scripts/connect-*`, `.github/workflows/connect-*.yml` or the storefront fork. Upstream files may be edited only where a task names them.
- Never put a seller key in `spree_api_keys`, never accept `csk_` outside `/api/v3/seller/*`, and never accept `sk_`/`pk_` on the seller MCP.
- No new user-visible text may name Spree, open source, spreecommerce.org or github.com/spree.
- Email is optional (`connect-market-connect-id-sign-in.md`). No feature may require a real email.
- Secrets live only in GitHub. No secret goes in code, logs or committed files.

## Open Questions

- **Seller MCP OAuth** (claude.ai and ChatGPT connectors): Connect ID as the authorization server needs a Zitadel resource or audience. Deferred.
- **Russian for the dashboards** (the admin and seller panels ship no `ru` locale): separate task after branding.
- **CLI and create-app** under `@cnt-ai`: phase 2.
- **DCR or CIMD for buyer connectors.** Pre-registered clients cover Claude and Cursor. ChatGPT and other consumer apps may need Dynamic Client Registration or Client ID Metadata Documents.
- **Connect ID for outside storefronts.** A developer's own website signs buyers in through Connect ID only if its redirect URI is registered in Zitadel. Who approves that, and how, is not decided yet.

## References

- `docs/plans/6.0-multi-vendor-marketplace.md`, `6.0-action-actors.md`, `6.0-mcp-server.md`, `6.0-mcp-oauth.md`, `6.1-store-mcp-server.md`
- `docs/plans/connect-market-connect-id-sign-in.md`
- Tasks: `docs/plans/connect-market-tasks/README.md`
