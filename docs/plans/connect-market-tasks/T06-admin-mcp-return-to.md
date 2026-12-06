# T06 — Staff MCP: return to the consent screen after Connect ID sign-in

Read `README.md` in this folder first.

## Goal

Staff connect an AI agent (Claude Code, Cursor) to `https://market.cnt.me/api/v3/admin/mcp`. The client opens `/oauth/authorize`, Rails redirects to the dashboard consent screen `/dashboard/<store_id>/oauth/authorize?…`, and if the person is not signed in the dashboard shows the Connect ID login. After the Connect ID login, the browser currently lands on `/dashboard` and the consent request is lost. Fix: after a successful Connect ID callback, send the browser back to the consent URL.

Do it entirely in our Rails app.

## You own these files

Create:
- `deploy/connect-market/server/app/controllers/concerns/connect_market/admin_return_to.rb`
- `deploy/connect-market/server/config/initializers/connect_market_admin_return_to.rb`
- `deploy/connect-market/server/spec/requests/connect_market/admin_return_to_spec.rb`

Edit:
- `deploy/connect-market/README.md`: add a section "## AI agents (MCP) for staff" (content in step 4).

## Forbidden

- Anything under `spree/` or `packages/`.
- Redirecting to any URL that is not under the dashboard path: an open-redirect risk.

## Step 1 — read (do not edit)

- `spree/api/app/controllers/spree/api/v3/oauth/authorizations_controller.rb`: `new` does `redirect_to consent_url, allow_other_host: true`; `consent_url` is private.
- `spree/api/app/controllers/spree/api/v3/admin/auth_controller.rb`:
  - `callback` (line ~84) handles the Connect ID redirect;
  - private `redirect_to_dashboard(error: nil)` (line ~210) is called with no error on success, and with an error on failure;
  - `dashboard_url` (line ~218).

## Step 2 — the concern

`ConnectMarket::AdminReturnTo` holds two modules.

**`AuthorizeRemembersConsent`**, prepended to `Spree::Api::V3::Oauth::AuthorizationsController`:
- override `new`;
- before calling `super`, write the cookie:
  ```ruby
  cookies.signed[:cm_admin_return_to] = {
    value: consent_url,
    expires: 10.minutes.from_now,
    path: '/',
    httponly: true,
    secure: request.ssl?,
    same_site: :lax
  }
  ```
- then call `super`.

**`CallbackReturnsToConsent`**, prepended to `Spree::Api::V3::Admin::AuthController`:
- override private `redirect_to_dashboard(error: nil)`:
  - read `target = cookies.signed[:cm_admin_return_to]`;
  - always delete it: `cookies.delete(:cm_admin_return_to, path: '/')`;
  - if `error.nil?` and `safe_return_to?(target)`, do `redirect_to target, allow_other_host: true` and return;
  - otherwise call `super`.
- private `safe_return_to?(target)`:
  - true only when `target` is a String;
  - `URI.parse(target)` succeeds;
  - its host is nil or equals `URI.parse(dashboard_url).host`;
  - its path starts with `URI.parse(dashboard_url).path` (or `/dashboard`) and contains `/oauth/authorize`;
  - rescue `URI::InvalidURIError` → false.
- Keep both overrides `private` where the original is private.

In the initializer:

```ruby
Rails.application.config.to_prepare do
  Spree::Api::V3::Oauth::AuthorizationsController.prepend(ConnectMarket::AdminReturnTo::AuthorizeRemembersConsent)
  Spree::Api::V3::Admin::AuthController.prepend(ConnectMarket::AdminReturnTo::CallbackReturnsToConsent)
end
```

Guard each line with `if defined?(...)`. Make prepending idempotent: skip if `ancestors.include?(mod)`.

## Step 3 — spec

`spec/requests/connect_market/admin_return_to_spec.rb`. Setup:
- `let!(:store) { create(:store, default: true) }`;
- an OAuth application for that store. Find its factory with `grep -rn "factory :oauth_application" spree/core/lib/spree/testing_support/factories`, or create one with `Spree::OauthApplication.create!(...)` after reading `spree/core/app/models/spree/oauth_application.rb` for the required attributes.

Cases:
1. `GET /oauth/authorize?client_id=<uid>&response_type=code&redirect_uri=<registered>&code_challenge=x&code_challenge_method=S256` responds 302 to a URL containing `/oauth/authorize`, and `response.cookies['cm_admin_return_to']` is present.
2. The Connect ID callback success path redirects to the remembered URL. Stubbing a real OIDC login is heavy, so test the module directly:
   - build a controller instance: `controller = Spree::Api::V3::Admin::AuthController.new`;
   - give it a request: `controller.request = ActionDispatch::TestRequest.create`, `controller.response = ActionDispatch::TestResponse.new`;
   - set the signed cookie through `controller.send(:cookies).signed[:cm_admin_return_to] = 'https://market.test/dashboard/store_x/oauth/authorize?a=1'`;
   - stub `dashboard_url` to return `'https://market.test/dashboard'`;
   - call `controller.send(:redirect_to_dashboard)`;
   - expect `controller.response.location` to equal the remembered URL.
   
   If the controller instance approach fails twice, write a small Rack-level test instead, or cover `safe_return_to?` only, and say so in NOTES.
3. `safe_return_to?` is false for `https://evil.test/dashboard/x/oauth/authorize`, for `https://market.test/other`, for `javascript:alert(1)`, for nil, and for `https://market.test/dashboard/store_x/orders`.
4. With `error: 'authentication_failed'`, the remembered URL is ignored and the redirect goes to `…/login?error=authentication_failed`.

Run `deploy/connect-market/server/script/vps-rspec.sh t06 spec/requests/connect_market/admin_return_to_spec.rb`, then the full suite with id `t06`.

## Step 4 — README section

Add to `deploy/connect-market/README.md`:

```markdown
## AI agents (MCP) for staff

The back office has an MCP server at `https://market.cnt.me/api/v3/admin/mcp`. An agent acts for the person who approves it, with that person's permissions.

1. In the admin dashboard open Settings → AI agents and register the client (for Claude Code pick the Claude Code preset). Copy its client ID.
2. Connect: `claude mcp add --transport http --client-id <client-id> --callback-port 3118 connect-market https://market.cnt.me/api/v3/admin/mcp`
3. In Claude Code run `/mcp`, choose connect-market and authenticate. The browser opens; sign in with Connect ID if asked, then approve.

Approving needs a staff role with the `write_oauth_applications` permission. Tokens last two hours and refresh automatically.
```

## Checklist

- [ ] No file under `spree/` changed.
- [ ] The cookie is signed, `httponly`, 10 minutes, path `/`.
- [ ] The redirect happens only on success and only to the dashboard consent path on our host.
- [ ] The cookie is deleted after the callback, whatever the outcome.
- [ ] Spec passes; full suite passes.
- [ ] README section added.
