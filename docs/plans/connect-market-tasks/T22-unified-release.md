# T22 — Integration review and one release (orchestrator only)

**Not for a Haiku agent.** The orchestrator runs this after every other task has been reported, reviewed and committed.

## Steps

1. **Integration review.**
   - `git diff <last release tag>..main --stat` must show no file under `spree/` or `packages/` beyond the ones the tasks name.
   - Read the diffs of every `prepend` on an upstream class: T02, T06, T07, T13, T14, T17.
   - Each must call `super` on the path it does not handle.
   - When two modules prepend the same class (`Spree::Api::V3::Oauth::AuthorizationsController`: T06 and T13; Store base: T14), check the order and that both still work.
2. **Ruby.** Run `deploy/connect-market/server/script/vps-rspec.sh final` (the whole suite) and get 0 failures.
3. **JavaScript.**
   - In the monorepo: both dashboard builds (T03 commands), the dist grep from T03, and `node --test scripts/connect-publish.test.mjs`.
   - In the storefront: `pnpm lint && pnpm exec tsc --noEmit && pnpm check:locales && pnpm test`, then commit and push.
4. **Variables.** Set the GitHub variable `CONNECT_BUYER_OAUTH_CLIENT_IDS` from the T17 rake output. Check that compose passes it to `web`.
5. **Release.** One `connect-deploy` release from `main`, with the storefront ref `main`.
6. **After the deploy**, on production:
   - `bin/rails connect_market:brand` and `bin/rails connect_market:mcp_clients`, then set the variable from step 4 if it changed, and redeploy only if it did;
   - `deploy/connect-market/server/script/mcp-smoke.sh https://market.cnt.me` → all `ok`;
   - screenshots of `/ru/ru`, `/dashboard` login, `/sellers` login and the storefront consent page: no Spree brand visible.
7. **Docs.**
   - Fill the client IDs into `deploy/connect-market/docs/mcp/*.ru.md` (T18's TODO list) and commit.
   - Update the RFC status, and the memory notes for deploy and brand.
8. **Hand-off to the user.** Release tag, links to the guides, and the one manual check each audience needs: a staff consent, a seller key, and a buyer consent.

## Amendment — release checks (orchestrator)

- Confirm `deploy.sh` runs `db:migrate`; T01 adds a table.
- After deploy, run `bin/rails connect_market:brand` once on production.
- Register the staff MCP client in Settings → AI agents, and have a staff member do one real consent in their own browser.
- Confirm the storefront build takes the fork's `main` with the brand and SDK commits.
- Rebuild the dashboards and rerun the T03 dist grep. If the SDK migration URL is still there, add the built SDK `dist` paths to the Vite plugin.
