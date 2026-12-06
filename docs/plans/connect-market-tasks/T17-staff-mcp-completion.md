# T17 — Staff MCP: finish the brand, register clients, smoke test

Read `README.md` in this folder first. T02, T03 and T06 must be finished. Read the RFC addendum, decisions 19–20.

## Goal

Staff can connect Claude Code, Claude (claude.ai and Desktop), ChatGPT or Cursor to `https://market.cnt.me/api/v3/admin/mcp`, and nothing they see says Spree:
1. Tool titles and descriptions are rebranded (tool **names** stay the same).
2. The "Connect an agent" sheet in the dashboard suggests the server name `connect-market-staff` instead of `spree`.
3. One rake task registers the standard OAuth clients, for staff and for buyers, idempotently, and prints their client IDs.
4. One smoke script checks every MCP and OAuth discovery endpoint on a running site.

## You own these files

Create:
- `deploy/connect-market/server/config/initializers/connect_market_mcp_tool_brand.rb`
- `deploy/connect-market/server/lib/tasks/connect_market_mcp_clients.rake`
- `deploy/connect-market/server/script/mcp-smoke.sh`
- `deploy/connect-market/server/spec/requests/connect_market/staff_mcp_brand_spec.rb`
- `deploy/connect-market/server/spec/tasks/connect_market_mcp_clients_spec.rb`

Edit:
- `deploy/connect-market/dashboard-brand/vite-plugin.mjs` (T03): add a `transform` hook, step 2. Change nothing else in it.

## Forbidden

- Anything under `spree/` or `packages/`.
- Renaming tools, or changing tool parameters or behaviour.
- Printing client secrets. These are public PKCE clients, with no secret. If the model creates one anyway, never print it.

## Step 1 — tool brand

Read `spree/mcp/lib/spree/mcp/tool_adapter.rb`: `ToolAdapter.build(tool)` is a singleton method (`class << self`) that calls `::MCP::Tool.define(name:, title:, description:, …)`.

Prepend a module to `Spree::Mcp::ToolAdapter.singleton_class` that overrides `build(tool)`:
- wrap the tool in a small `SimpleDelegator` whose `title` and `description` return `ConnectMarket::Branding.rebrand(super)`;
- call `super(wrapped)`.

Read `build` to check which tool methods it calls. If it calls `tool.class.…` or reads instance variables, wrapping may not work. In that case call `super(tool)`, then rebrand the returned tool class's `description` and `title` if the MCP gem exposes setters (read the `mcp` gem's `MCP::Tool`). If neither works, report it.

Spec (`staff_mcp_brand_spec.rb`): build `Spree::Mcp::Server.for(context)` as T02's spec does, and list its tools:
- no title or description contains `Spree` as a standalone word;
- the tool names are unchanged (compare with the list before the prepend, by calling the original through a fresh registry, or by checking one known name, such as `describe_resource`).

## Step 2 — dashboard sheet command

`packages/dashboard/src/components/spree/mcp-connect-sheet.tsx` builds commands such as:
- ``claude mcp add --transport http --client-id ${clientId} --callback-port ${CLAUDE_CODE_PORT} spree ${url}``
- ``codex mcp add spree --url ${url}``

In `vite-plugin.mjs` add:

```js
transform(code, id) {
  if (!id.split('?')[0].endsWith('/components/spree/mcp-connect-sheet.tsx')) return null
  return code.replaceAll(' spree ${url}', ' connect-market-staff ${url}').replaceAll('mcp add spree ', 'mcp add connect-market-staff ')
}
```

Check the exact substrings in the file first. After the build, `grep -o "connect-market-staff" packages/dashboard-starter/dist -r | head -2` must find it, and `grep -rn "mcp add spree" packages/dashboard-starter/dist` must find nothing. Use the build commands from T03.

## Step 3 — client registration rake task

`connect_market:mcp_clients` (in `connect_market_mcp_clients.rake`):
- For the default store, ensure these `Spree::OauthApplication` records exist. Find by `name`; create if missing; update the redirect URIs if they differ:

  | name | redirect URIs (one per line) |
  | --- | --- |
  | `Claude (staff)` | `https://claude.ai/api/mcp/auth_callback`, `http://127.0.0.1/callback`, `http://localhost:3118/callback` |
  | `ChatGPT (staff)` | `https://chatgpt.com/connector_platform_oauth_redirect`, `http://127.0.0.1/callback` |
  | `Cursor (staff)` | `cursor://anysphere.cursor-retrieval/oauth/user-mcp/callback` |
  | `Claude (buyers)` | same as Claude (staff) |
  | `ChatGPT (buyers)` | same as ChatGPT (staff) |
  | `Cursor (buyers)` | same as Cursor (staff) |

- Copy the attributes the dashboard sends when it registers a client. Read `packages/dashboard/src/components/spree/mcp-connect-sheet.tsx` (`register`) and the admin `applications_controller.rb` (`spree/api/app/controllers/spree/api/v3/admin/oauth/applications_controller.rb`) for the model's required fields: `confidential: false` if it exists, scopes, etc.
- Verify the Cursor callback against Cursor's current documentation (WebSearch "Cursor MCP OAuth redirect URI"). Write the source URL as a comment next to it. If you cannot confirm it, keep the value and say so in NOTES.
- Print one line per client: `<name>\t<uid>`.
- At the end print `CONNECT_BUYER_OAUTH_CLIENT_IDS=<comma-separated buyer UIDs>`. The orchestrator stores it as a GitHub variable.

Spec (`connect_market_mcp_clients_spec.rb`): invoking the task twice creates six applications, not twelve; changing a redirect URI and invoking again restores it.

## Step 4 — smoke script

`script/mcp-smoke.sh <origin>` (default `https://market.cnt.me`), using `curl -s -o /dev/null -w '%{http_code}'` plus header greps, prints `ok` or `FAIL` per line and exits 1 on any failure:
1. `POST <origin>/api/v3/admin/mcp` without a token → 401, and `WWW-Authenticate` contains `protected-resource/admin`.
2. `POST <origin>/api/v3/store/mcp` without a token → 401, and the header contains `protected-resource/store`.
3. `POST <origin>/api/v3/seller/mcp` without a key → 401.
4. `GET <origin>/api/v3/oauth/protected-resource/admin` → 200; `…/store` → 200, and the body contains `"shop"`.
5. `GET <origin>/.well-known/oauth-authorization-server` → 200.
6. No response body contains `spreecommerce`.

Never send credentials in this script. Run it with `bash -n` locally. The orchestrator runs it against production after the release.

Run `deploy/connect-market/server/script/vps-rspec.sh t17 spec/requests/connect_market/staff_mcp_brand_spec.rb spec/tasks/connect_market_mcp_clients_spec.rb`, then the full suite with id `t17`.

## Checklist

- [ ] Tool titles and descriptions say Connect Market; names unchanged.
- [ ] The dashboard sheet suggests `connect-market-staff`.
- [ ] Rake task is idempotent and prints UIDs plus the buyer allow-list line.
- [ ] Smoke script passes `bash -n` and covers all three endpoints and both metadata documents.
- [ ] Specs pass; full suite passes.
