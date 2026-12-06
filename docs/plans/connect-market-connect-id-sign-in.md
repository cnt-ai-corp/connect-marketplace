# Connect Market: Connect ID as the only sign-in, for everyone

**Status:** In Progress — RFC accepted 2026-12-06 (customers created on first sign-in; seller UI option B; storefront fork `cnt-ai-corp/connect-market-storefront`; no Connect ID roles; RP-initiated logout for staff and sellers). Admin dashboard done; sellers, storefront and logout remain
**Target:** Connect Market (fork of Spree 6.1.0.dev), not upstream Spree
**Depends on:** `6.0-platform-auth.md` (strategy registries, `OidcStrategy`, refresh tokens); `deploy/connect-market/`
**Author:** Connect Market team + Claude
**Last updated:** 2026-12-06
**Tracking:** Linear — · GitHub — (fork-only RFC; an upstream PR is proposed in Migration Path, step 6)

## Summary

Connect Market should have a single way in: **Connect ID** (our Zitadel, issuer `https://login.cnt.me`). This covers three audiences:

- staff on the admin dashboard (`/dashboard`);
- marketplace sellers on the seller panel (`/sellers`);
- customers on the storefront (`market.cnt.me`).

Today only staff have it. Upstream Spree offers SSO on the admin dashboard and nowhere else: the seller panel and the storefront offer only email and password. This RFC adds Connect ID for sellers and customers **as extensions that live in our own paths**, so a weekly `sync-marketplace` merge of spree/spree stays conflict-free. The one generic gap, SSO in the seller panel, is also offered upstream, so our extension can later be deleted.

## Research: how others do it

The full report, with sources, is in the "Research notes" section at the end. The patterns we adopt:

1. **One identity provider, several audiences, each with its own callback.** Medusa v2 registers auth per actor type (`user`, `customer`, and custom actors such as `vendor` in its marketplace recipe), with a callback per actor. Saleor's OpenID Connect plugin has separate "use for staff" and "use for customers" switches. Vendure splits shop and admin `AuthenticationStrategy` lists. Spree already has this shape: `Spree.admin_` / `seller_` / `store_authentication_strategies`.
2. **Authentication in the identity provider, authorization in the app.** The provider proves who the person is. The app decides what they may do: staff role, seller membership, customer. Admin and seller rights stay in Spree and are never granted from provider claims.
3. **Link accounts by `sub`, adopt by verified email only.** The provider's subject (`sub`) is the stable key, stored in `spree_user_identities`. An existing account may adopt a login only when the provider asserts `email_verified`. Spree's `OidcStrategy` already does this.
4. **Just-in-time provisioning for customers only.** A customer account may be created on first sign-in, as Saleor and Shopify customer accounts do. Staff and sellers are never created this way: they must be invited first, as Mirakl and Sharetribe do for operators and vendors. Otherwise every Connect ID user would become staff.
5. **Break-glass access.** SSO-only setups keep one documented way back in when the provider is down. For us that is the repository variable `CONNECT_ID_PASSWORD_LOGIN`, plus `rails runner` on the server.

## Key Decisions (do not deviate without discussion)

- **Extend, do not modify.** Every piece lives in Connect Market's own paths:
  - Rails: `deploy/connect-market/server/` (initializers, `app/`, `lib/`, `config/routes.rb`);
  - seller-panel host app: `deploy/connect-market/seller-panel/`;
  - storefront: our storefront fork, in new files only.

  Upstream files under `spree/` and `packages/` are not edited, with one exception, chosen by option B in section 3: the seller `LoginPage` gains SSO buttons. That patch is generic, proposed to spree/spree as a pull request, and dropped from our fork once released.
- **One Connect ID client: `cnt-market-web`.** It is a confidential web client with one redirect URI per audience. Surfaces share the client, not the callback. One client means one secret in GitHub. Per-surface callbacks keep each audience's cookies and checks apart.
- **The registry key is `zitadel` everywhere.** The `spree_user_identities.provider` value is therefore the same on all surfaces, and a person who is both staff and a seller (the same `Spree::AdminUser`) has one identity row.
- **The exchange runs on the server, not in the browser.** Codes are exchanged for tokens by Rails (staff and sellers) or by the Next.js server (customers). Provider tokens never reach browser JavaScript. Every flow carries `state`, which is signed, tied to a nonce cookie and expires in 15 minutes, plus PKCE `S256`.
- **Provisioning rules:**

  | Audience | Unknown Connect ID user | Known verified email |
  | --- | --- | --- |
  | Staff | rejected (`account_not_provisioned`) | linked |
  | Seller | rejected; must be invited to a seller | linked; must have seller membership |
  | Customer | `Spree::Customer` created (first name, last name and email from claims) | linked |

- **Connect-ID-only mode also closes every self-service password door, not just the login form.** In that mode our `routes.rb` answers `404` for:
  - `POST /api/v3/store/customers` (registration);
  - `/api/v3/store/auth/password_resets`;
  - the admin and seller `auth/password_resets` routes.

  Our app's routes are drawn before the Spree engine mount, so they take precedence without editing upstream. The reason is an account-takeover path: without this, an attacker could register `victim@x` with a password, keep the session, and the victim's later Connect ID login would link to the attacker's account. As a second safeguard, the first link of a Connect ID identity to an existing account revokes that account's refresh tokens and clears its password.
- **Passwords go away from the user interface, not from the models.** We hide password forms and remove the `:email` strategies through configuration. `password_digest` columns and upstream password endpoints stay, which avoids conflicts and keeps break-glass working.
- **Synthetic phone emails** (`<digits>@phone.id.cnt.me`) are verified but never match staff or sellers. They are fine for customers.

## Design Details

### 1. A shared strategy: `ConnectId::CodeExchangeStrategy` (Rails, ours)

`deploy/connect-market/server/app/models/connect_id/code_exchange_strategy.rb` subclasses `Spree::Authentication::Strategies::OidcStrategy`. Discovery, ID-token verification and identity linking are reused unchanged. It adds:

- `authenticate` reads `params[:code]` and, when PKCE is used, `params[:code_verifier]`. It exchanges the code with the factory's fixed `redirect_uri`. Each registry gets its own factory: admin, seller and store each have their own callback, and the redirect URI is never taken from the request. The token exchange must send exactly the URI the authorize step used. Upstream's `OidcStrategy#authenticate` refuses password-style login. This override is what lets the **existing** `POST /api/v3/{seller,store}/auth/login` endpoints accept `{ provider: "zitadel", code, … }` with no upstream controller changes.
  - *Verified by reading the code:* those endpoints pass the raw `params` to the strategy. `request_params 'LoginParams'` only feeds the OpenAPI schema and permit lists; it does not validate at runtime. A request spec will confirm this.
- `provision: :customer` creates the customer when no linked account exists (customers only).

It is registered in `config/initializers/connect_id.rb` into all three registries, and `:email` is removed from each when `CONNECT_ID_PASSWORD_LOGIN=false`.

### 2. Staff: already done

The admin dashboard uses upstream's redirect flow (`/api/v3/admin/auth/callback/zitadel`) and its native "Continue with Connect ID" button. Only one item is left: admin invitations. The accept page asks for a password. Until the upstream PR (step 6) lands, invited staff accept as usual and then sign in with Connect ID using the invited email.

### 3. Sellers

Server (ours): `ConnectId::SellerSsoController` in the server app, routed with `Spree::Core::Engine.add_routes` in our `config/routes.rb`:

- `GET /api/v3/seller/auth/connect_id/start` — mints `state`, a nonce cookie and a PKCE verifier (cookies under the seller auth cookie path), then redirects to Connect ID.
- `GET /api/v3/seller/auth/connect_id/callback` (the redirect URI) — checks `state`, exchanges the code through the strategy, and checks the account is active and `seller_member?`. It then sets the **same** signed `spree_seller_refresh_token` cookie upstream uses and redirects to `/sellers`. The panel signs in through its normal boot refresh. On failure it goes to `/sellers/login?error=<code>`.

The controller includes upstream's `Spree::Api::V3::Seller::AuthCookies` rather than copying cookie names. That is the one runtime coupling, and our request specs cover it.

- *Verified:* the panel signs in on load. `AuthProvider` in `dashboard-core` calls `auth.refresh()` on mount, which sends the seller refresh cookie. So "callback sets cookie → redirect to `/sellers`" lands signed in.

Frontend: **the least certain part.** The seller login page (`packages/seller-dashboard/src/pages/login.tsx`) renders only a password form, and the seller panel cannot yet add or replace pages through plugins. There are two options, with their real costs:

| | A — overlay from our own host app | B — small patch to the seller `LoginPage` (recommended) |
| --- | --- | --- |
| What | Our copy of the seller starter registers an `app.root` slot that draws a full-screen "Continue with Connect ID" overlay on `/login`. | `LoginPage` renders redirect providers from `GET /seller/auth/providers`, exactly like the admin login. We carry it until the upstream PR (step 6) is released. |
| Upstream files edited | none, but the host app must join the pnpm workspace: `pnpm-workspace.yaml` **and `pnpm-lock.yaml`**, which conflict on almost every sync | 1 file (`login.tsx`), plus a `defaultValue` for the button text (no locale edits) |
| Risk | `AppRootSlot` sits beside `<RouterProvider>`, not inside it, so it can only read `window.location` and draw over the page. It is a fragile hack and needs a spike first. | Conflicts only if upstream edits the seller login page; disappears once upstream accepts the PR. |

Recommendation: B. It is the generic feature upstream lacks (platform-auth Phase 7), so the patch is temporary by design, and its conflict surface is smaller than A's lockfile churn. Seller team invitations work as for staff: the person accepts the invite and then signs in with Connect ID.

### 4. Customers (storefront)

The storefront is our fork `cnt-ai-corp/connect-market-storefront` of `spree/storefront`. New files only, apart from the two edits listed below:

- `src/app/auth/connect-id/start/route.ts` — mints state, nonce and PKCE (httpOnly cookies) and redirects to Connect ID with `redirect_uri=https://market.cnt.me/auth/connect-id/callback`.
- `src/app/auth/connect-id/callback/route.ts` — checks state, then calls `POST /api/v3/store/auth/login { provider: "zitadel", code, code_verifier, redirect_uri }`. Next it runs the storefront's existing `finalizeAuth` (sets cookies, merges the guest cart) and redirects back to where the person started.
- `src/components/connect-id/ConnectIdButton.tsx`.
- `src/lib/connect-id/session.ts` — our own copy of the cookie and cart steps in `finalizeAuth`, which upstream does not export (`src/lib/data/customer.ts`). Copied, not exported, so `customer.ts` stays untouched.
- Three small upstream edits, listed here so we know where conflicts can arise:
  - the login form in `account/page.tsx` is replaced by `<ConnectIdButton/>`;
  - so is the register page, whose button uses `prompt=create`;
  - so is the wholesale sign-in wall.

  If upstream changes those files, we re-apply three small swaps.
- *Spike before release:* the storefront uses the npm `@spree/sdk ^6.0.7` against our 6.1.0.dev API. Build and smoke-test the storefront (catalog, cart, checkout) before it joins the release workflow.

### 5. Deployment

- The storefront container is added to `compose.yml`. Caddy routes `/api/v3/*`, `/dashboard*`, `/sellers*`, `/rails/*`, `/oauth/*`, `/.well-known/*`, `/jobs*` and `/up` to Rails, and everything else to Next.js.
- The release workflow builds `connect-marketplace` and `connect-market-storefront` and deploys both.
- New GitHub secrets: `SPREE_PUBLISHABLE_KEY` (a storefront API key, created once) and `STOREFRONT_SESSION_SECRET`.
- Connect ID client `cnt-market-web` gets two more redirect URIs: `https://market.cnt.me/api/v3/seller/auth/connect_id/callback` and `https://market.cnt.me/auth/connect-id/callback`.

### Upstream conflict surface

| Area | Upstream files edited |
| --- | --- |
| Rails strategy, seller controller, routes, initializer | none (our `deploy/connect-market/server`) |
| Seller panel UI | option B: `packages/seller-dashboard/src/pages/login.tsx` (temporary, offered upstream); option A: `pnpm-workspace.yaml` + `pnpm-lock.yaml` |
| Admin dashboard | none |
| Storefront (separate fork) | 3 files (login, register, wholesale wall), small swaps |
| Root monorepo | none with option B |

## Migration Path

1. Connect ID: add the two redirect URIs to `cnt-market-web` (Zitadel session / connect-zitadel repo).
2. Rails: `CodeExchangeStrategy`, registered for seller and store, plus request specs for seller and store login with a code (WebMock for the provider).
3. Sellers: our controller, plus the seller UI option the user chooses (B recommended). Then a Playwright spec: `/sellers` shows only the Connect ID button, and a mocked callback signs the seller in.
4. Storefront: fork it, add the route handlers and button, then the Dockerfile, compose and Caddy routes, and the release workflow.
5. Switch `CONNECT_ID_PASSWORD_LOGIN=false` for all surfaces. This removes `:email` from all three registries and closes registration and password-reset routes. Request specs cover the closed routes. Rehearse break-glass once.
6. Upstream: open a spree/spree pull request for "SSO in the seller panel": `Seller::AuthController#callback` plus provider buttons on the seller `LoginPage`, mirroring admin. When it is released, drop our seller controller and slot, and switch to the upstream redirect flow.

## Constraints on Current Work

- New Connect Market code goes under `deploy/connect-market/` or the storefront fork, never into `spree/` or `packages/`.
- Do not grant staff or seller rights from provider claims or roles. Spree membership is the only authorization source.
- Any new secret goes into the repository's GitHub secrets and the workflow's `.env` step.
- Email is optional. Some Connect ID users have none: phone-only users carry Zitadel's `<digits>@phone.id.cnt.me`, and others have no email claim. People are identified by `sub`, never by email. A customer without a verified email gets `<sub>@no-email.id.cnt.me` (`ConnectId::SyntheticEmail`); mail to either synthetic domain is dropped by an ActionMailer interceptor. Every feature, including checkout and notifications, must work without a real email.
- Connect ID test accounts (`*.test`, +7 999 000 010x, fixed codes) may sign in on production. Customers created from them get `metadata.connect_id_test_account = true`, so they can be filtered or cleaned.

## Open Questions

_Decided 2026-12-06:_ question 1 — no roles for now; question 2 — staff and seller sign-out also ends the Connect ID session, customers stay signed in to Connect ID. RP-initiated logout needs the dashboards' sign-out to redirect to `end_session_endpoint`. That lives in `dashboard-core`'s `AuthProvider`, so it rides in the same upstream PR as the seller login (step 6) and is built after sellers and storefront.

0. **Unverified:** does Zitadel accept PKCE on `cnt-market-web`, a confidential `client_secret_post` client created without PKCE? If it does not, the server-side flows drop PKCE and rely on the client secret plus signed `state` and nonce, which is still compliant with RFC 9700 for confidential clients.

1. Should Connect ID project roles (`urn:zitadel:iam:org:project:roles`) **gate** access? For example, only people granted `market.seller` may enter `/sellers`. Proposal: not now. Spree membership is enough, and roles add a second source of truth.
2. Logout: should signing out of Connect Market also end the Connect ID session (RP-initiated logout via `end_session_endpoint`)? Proposal: for staff and sellers, yes. For customers, no (a shared Connect ID session is a feature).
3. Customers with only a phone number get a synthetic email. Should receipts and other customer emails go to a separate contact email collected at checkout? Spree already asks for an email at checkout.
4. Invitations: should accepting a staff or seller invite go straight through Connect ID instead of setting a password? That is an upstream-shaped change, proposed with step 6.

## References

- `docs/plans/6.0-platform-auth.md` — Phase 7 (SSO in the React dashboard)
- `spree/core/app/models/spree/authentication/strategies/oidc_strategy.rb`
- `deploy/connect-market/README.md`, `.github/workflows/connect-deploy.yml`

## Research notes

Every platform below keeps one identity and links it to separate actor records: staff, seller, customer. The app, not the identity provider, decides which surface a person may enter.

- **Medusa v2**
  - One auth identity serves several actor types, recorded as `customer_id`, `user_id` or a custom `vendor` in `app_metadata`.
  - Routes are per actor: `/auth/{actor_type}/{provider}/callback`.
  - `authMethodsPerActor` limits providers per actor, for example `user: ["oidc"]`, which gives "IdP only".
  - On an email collision it refuses to link silently.
  - Sources: docs.medusajs.com/resources/commerce-modules/auth/auth-identity-and-actor-types · …/authentication-route · …/auth-providers · …/recipes/marketplace/examples/vendors
- **Saleor**
  - One OIDC plugin for staff and customers. Staff are recognised by email domain or `saleor:*` permission scopes, and permissions can be mapped from the identity provider.
  - Weak points to avoid: it ignores `email_verified` and matches users by email, so an email change creates a new account.
  - Source: docs.saleor.io/developer/app-store/plugins/oidc
- **Vendure**
  - Separate shop and admin `AuthenticationStrategy` lists. Native password login is simply left out of the list.
  - `ExternalAuthenticationService` links accounts with `verified: true` only when the identity provider proves the email. Since 3.7 an unverified link throws `UnverifiedExternalEmailError`.
  - Source: docs.vendure.io/guides/core-concepts/auth/
- **Shopify**
  - Customer accounts can use the merchant's own OIDC provider: authorization-code flow, refresh tokens, RP-initiated logout only. This replaces Multipass.
  - Staff SSO uses SAML and can be set to "Required". There is no backup password, so recovery goes through Shopify support, which is the failure mode we avoid with break-glass.
  - Sources: help.shopify.com/en/manual/customers/customer-accounts/sign-in-options/identity-provider/requirements · shopify.dev/docs/api/customer-authentication/single-sign-on · help.shopify.com/en/manual/organization-settings/security/saml
- **Marketplaces**
  - Sharetribe links a login to an existing account only on a verified-email match.
  - Marketplacer sends seller sign-in through the operator's identity provider.
  - Mirakl gives one SSO identity that can belong to many sellers, followed by a store picker (Spree's seller picker matches this).
  - No public source describes invitation handling when login is SSO-only. The common pattern is to create the seller record first and link the person on first login.
  - Sources: sharetribe.com/docs/concepts/users-and-authentication/social-logins-and-sso/ · support.marketplacer.com/hc/en-us/articles/30482362311821
- **Zitadel**
  - One project can hold several apps sharing its roles. An app can have several redirect URIs, and `state` tells scenarios apart.
  - PKCE is recommended for every app type.
  - The roles claim is `urn:zitadel:iam:org:project:roles`, and needs "Assert Roles on Authentication".
  - "Check Role Assignment on Authentication" applies to the whole project. With it on, customers without a role would be locked out.
  - `prompt=create` opens registration directly.
  - Logout is RP-initiated through `/oidc/v1/end_session`; back-channel logout is supported.
  - Sources: zitadel.com/docs/guides/manage/console/projects · …/integrate/login/oidc/login-users · …/integrate/retrieve-user-roles · …/apis/openidoauth/endpoints · …/integrate/login/oidc/logout
- **Security**
  - Only `iss` + `sub` is a stable key; email "MUST NOT be used as unique identifiers" (OpenID Connect Core §5.7).
  - Redirect URIs must match exactly; use PKCE, `state` and `nonce` (RFC 9700).
  - Keep break-glass accounts that do not depend on the identity provider, alert on every use, and test them regularly (Microsoft Entra emergency-access guidance).

What this changes in the design above:
- `prompt=create` is used for the storefront's "Create account" link.
- Open question 1 (roles) stays open. If we ever enforce roles, the staff apps go in a separate Zitadel project, so that "Check Role Assignment" does not lock out customers.
- Break-glass, written down honestly. Today the only admin's password is random and was never stored, and GitHub secrets cannot be read back. So recovery is:
  1. `ssh marketplace`;
  2. in `/opt/marketplace`, run `docker compose exec web bin/rails runner '…password = …'` for a known admin;
  3. set the repository variable `CONNECT_ID_PASSWORD_LOGIN=true`;
  4. run the deploy workflow.

  Steps 3 and 4 show up in the Actions history. It is documented in `deploy/connect-market/README.md`.
- A second Zitadel client for the storefront was considered (the research's Option A) and declined for now. One client means one secret, and callbacks per surface already separate audiences. We split later if the storefront needs different branding or token settings.
- The research's Option B was rejected: SPAs as public clients with Rails checking Zitadel tokens directly. It would change every Spree API authenticator, which is the opposite of extending.
