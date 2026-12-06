# Connect Market tasks — rules for every agent

Design: `docs/plans/connect-market-platform-integrations.md`. Each task file in this folder is a complete brief. Read this page first, then your task file, then do exactly what the task says.

## Where things are

| What | Path |
| --- | --- |
| Monorepo (Spree fork) | `/Users/zurabmagomadov/projects/connect-marketplace` |
| Our Rails app (extension app, Ruby 4, Rails 8.1) | `deploy/connect-market/server` |
| Upstream Rails gems (read only unless the task says otherwise) | `spree/` |
| Upstream TypeScript packages (read only unless the task says otherwise) | `packages/` |
| Brand assets (ready to use) | `deploy/connect-market/brand/` — `mark.svg`, `logo.svg`, `favicon.svg`, `favicon.ico`, `favicon-{16,32,48,180,192,512}.png`, `logo-dark-text.png`, `logo-light-text.png`, `social-image.png` |
| Storefront fork (Next.js) | `/Users/zurabmagomadov/projects/connect-market-storefront` |
| Production | https://market.cnt.me (do not change it) |

## Golden rules

1. **Touch only the files your task lists.**
   - "Create" means the file does not exist yet. "Edit" means change only what the task describes.
   - If you believe another file must change, stop and say so in your report. Do not change it.
2. **Never run git commands that write:** commit, push, add, stash, checkout, reset, restore, rebase, merge, `rm` of tracked files. Other agents work in the same folder at the same time. `git status` and `git diff` are fine.
3. **Never touch production.**
   - No ssh except through `deploy/connect-market/server/script/vps-rspec.sh`.
   - No deploys, no `gh release`, no `gh workflow run` unless your task says so.
4. **Secrets.** Never print, log, write or commit a secret, token or password. Read secrets only from where the task says.
5. **Brand.** New user-visible text never mentions Spree, "open source", "открытый исходный код", spreecommerce.org or github.com/spree. The brand is **Connect Market**.
   - Code identifiers, API headers (`X-Spree-*`), Ruby/TS module names and `@spree/*` package imports stay as they are.
6. **Style.**
   - Ruby: Rails 8.1 conventions, `frozen_string_literal` not required, two-space indent.
   - TypeScript: biome formatting (`pnpm exec biome check --write <file>` from the monorepo root).
   - Comments only for non-obvious code, in plain English.
7. **API contract** (from `AGENTS.md`):
   - prefixed IDs on the wire (`prefixed_id`), never raw integer IDs;
   - no Ruby class names in responses;
   - money is never a float;
   - every lookup scoped to the current seller or store.
8. **Email is optional.** Never require a real email for any feature.
9. **Do not stop or restart servers that are already running.**
10. **Other agents work in the same folder.** If the full suite fails only in specs or files you do not own, rerun once; if it still fails there, report it and do not fix it.
11. **When stuck after two attempts at the same error, stop** and report what you tried and the exact error. Do not invent workarounds outside your task.

## Running Ruby specs

The local Ruby is too old. Specs run on the VPS with Ruby 4. Pass your task ID in lowercase (for example `t01`) so your run is isolated:

```bash
cd /Users/zurabmagomadov/projects/connect-marketplace
deploy/connect-market/server/script/vps-rspec.sh t01 spec/models/connect_market   # some specs
deploy/connect-market/server/script/vps-rspec.sh t01                               # all specs
```

- A run takes 2–5 minutes.
- The last lines show `N examples, M failures`, and failures are printed above them.
- The whole suite must stay green: run all specs once at the end.

Spec helpers already exist:
- `spec/rails_helper.rb` (FactoryBot with Spree factories, WebMock, transactional fixtures);
- `spec/support/connect_id_stub.rb`.

Spree factories you can use:
- `create(:store, default: true)`;
- `create(:seller, :approved, store: store)`;
- `create(:admin_user, :without_admin_role)`;
- `create(:role, name: 'Seller', resource: seller, permissions: %w[write_products])`;
- `seller.add_user(user, role)`;
- `create(:customer)`.

Example setup copied from an existing spec (`spec/requests/connect_id/seller_sign_in_spec.rb`):

```ruby
let!(:store) { create(:store, default: true) }
let(:seller) { create(:seller, :approved, store: store) }
let(:seller_role) { create(:role, name: 'Seller', resource: seller, permissions: %w[write_products]) }
let(:seller_user) do
  create(:admin_user, :without_admin_role).tap { |user| seller.add_user(user, seller_role) }
end
```

A seller JWT for request specs:

```ruby
token = Spree::Api::V3::TestingSupport.generate_jwt(seller_user, audience: Spree::Api::V3::JwtAuthentication::JWT_AUDIENCE_SELLER)
headers = { 'Authorization' => "Bearer #{token}", 'X-Spree-Seller-Id' => seller.prefixed_id }
```

`Spree::Api::V3::TestingSupport` is in `spree/api/lib/spree/api/testing_support/v3/base.rb`. Require it in your spec with `require 'spree/api/testing_support/v3/base'` if the constant is missing.

## Running JavaScript checks

From the monorepo root:
- `pnpm exec biome check <files>`
- `pnpm --filter <package> exec tsc --noEmit -p .`
- `pnpm --dir packages/<starter> build`

Storefront: run `pnpm lint`, `pnpm exec tsc --noEmit` and `pnpm test` in its folder.

## Your final report (always this shape)

```
TASK: Txx
STATUS: done | blocked
FILES CHANGED: (list every path, created or edited)
CHECKS: (each command you ran and its last 5 lines)
CHECKLIST: (copy the task checklist, mark each [x] or [ ] with a reason)
NOTES: (anything the orchestrator must know; problems; things you did not do)
```

## Task list

| ID | Wave | Title | Depends on |
| --- | --- | --- | --- |
| T01 | 1 | Seller API key model and migration | — |
| T02 | 1 | Rails branding (MCP, API strings, error pages, store data) | — |
| T03 | 1 | Dashboard and seller panel branding | — |
| T04 | 1 | Storefront branding | — |
| T05 | 1 | npm publish pipeline under @cnt-ai | — |
| T06 | 1 | Staff MCP: return to consent after Connect ID sign-in | — |
| T07 | 2 | Seller API key authentication on the Seller API | T01 |
| T08 | 2 | Seller API key management endpoints | T01 |
| T09 | 2 | Storefront uses @cnt-ai packages | T05 published |
| T10 | 3 | Seller MCP endpoint and tools | T07 |
| T11 | 3 | Seller panel: API keys and MCP card | T08 |
| T12 | 3 | Seller integration guide and SDK example | T07, T10 |
| T13 | 4 | Buyer OAuth: store resource, `shop` scope, consent API | T06 |
| T14 | 5 | Store API accepts buyer OAuth tokens | T13 |
| T15 | 5 | Storefront: buyer consent page for AI apps | T13 |
| T16 | 6 | Buyer MCP server, plus toolsets for buyer and seller servers | T10, T14 |
| T17 | 4 | Staff MCP: tool brand, client registration, smoke script | T02, T03, T06 |
| T18 | 7 | MCP connection guides (staff, sellers, buyers) | T10, T16, T17 |
| T19 | 7 | Developer documentation index | T12, T18, T20, T21 |
| T20 | 4 | Developer guide: own website with the store SDK | published packages |
| T21 | 4 | Developer guide: back-office automation with the admin SDK | published packages |
| T22 | 8 | Integration review and one release (orchestrator only) | all |
