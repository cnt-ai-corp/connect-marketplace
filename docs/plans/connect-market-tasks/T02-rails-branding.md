# T02 — Rails branding (MCP, API strings, error pages, store data)

Read `README.md` in this folder first.

## Goal

Every string the Rails app shows to people or AI agents says **Connect Market**, never Spree, open source or spreecommerce.org. Do it **from our app** (`deploy/connect-market/server`) by overriding, never by editing `spree/`.

## You own these files

Create:
- `deploy/connect-market/server/config/initializers/connect_market_branding.rb`
- `deploy/connect-market/server/config/locales/connect_market.en.yml`
- `deploy/connect-market/server/config/locales/connect_market.ru.yml`
- `deploy/connect-market/server/public/404.html`
- `deploy/connect-market/server/public/422.html`
- `deploy/connect-market/server/public/500.html`
- `deploy/connect-market/server/lib/tasks/connect_market_brand.rake`
- `deploy/connect-market/server/lib/connect_market/brand/logo-dark-text.png` (copy of `deploy/connect-market/brand/logo-dark-text.png`)
- `deploy/connect-market/server/lib/connect_market/brand/favicon-512.png` (copy of `deploy/connect-market/brand/favicon-512.png`)
- `deploy/connect-market/server/public/favicon.ico` (copy of `deploy/connect-market/brand/favicon.ico`)
- `deploy/connect-market/server/spec/requests/connect_market/branding_spec.rb`

Edit:
- `deploy/connect-market/compose.yml`: add one line to the `web` service `environment:` block, `SPREE_UPDATE_CHECK_DISABLED: "true"`.
- `deploy/connect-market/env.example`: add the line `SPREE_UPDATE_CHECK_DISABLED=true   # no upstream update notices in the dashboards`.

## Forbidden

- Anything under `spree/` or `packages/`.
- Changing API behaviour: status codes, JSON keys, headers. Only text values change.

## Step 1 — read the originals (do not edit them)

1. `spree/mcp/lib/spree/mcp/server.rb`: `INSTRUCTIONS` (around line 30) and `Server.for` (around line 65), which builds `AdminServer.new(name: 'spree-admin', title: "#{context.store.name} (Spree admin)", version: Spree.version, instructions: INSTRUCTIONS, ...)`.
2. `spree/mcp/app/controllers/spree/api/v3/admin/mcp_controller.rb`: `refuse_unauthenticated` (around line 186).
3. `spree/api/app/controllers/spree/api/v3/discovery_controller.rb`: the `name` and description strings that say "Spree Commerce".
4. `spree/api/app/controllers/concerns/spree/api/v3/service_links.rb`: `DOCS_URL`, `AGENT_DOCS_URL`.
5. `spree/api/app/controllers/spree/api/v3/oauth/metadata_controller.rb`: line 40, `resource_documentation`.
6. `spree/api/config/locales/en.yml` and `spree/core/config/locales/en.yml`: find every value containing `Spree` with `grep -n "Spree" spree/api/config/locales/en.yml spree/core/config/locales/en.yml`.

## Step 2 — initializer

Create `config/initializers/connect_market_branding.rb`. Use `Rails.application.config.to_prepare do ... end` so it survives reloads. Inside, use `prepend` with modules defined in a `ConnectMarket::Branding` namespace. Required overrides:

1. **MCP server identity.** Prepend a module to `Spree::Mcp::Server::AdminServer` that overrides `initialize(**kwargs)`. Before calling `super(**kwargs)`, rewrite:
   - `kwargs[:name] = 'connect-market-admin'`
   - `kwargs[:title] = kwargs[:title].to_s.sub('(Spree admin)', '(Connect Market admin)')`
   - `kwargs[:instructions] = ConnectMarket::Branding.rebrand(kwargs[:instructions])`

   Guard it with `if defined?(Spree::Mcp::Server::AdminServer)`. Check that `AdminServer#initialize` takes keyword arguments by reading the file. If it does not, report and stop this item.
2. **`ConnectMarket::Branding.rebrand(text)`**: a module function. `nil` returns `nil`. Otherwise it replaces brand words only, never identifiers:
   - `"Spree Commerce"` → `"Connect Market"`
   - `"Spree admin"` → `"Connect Market admin"`
   - the standalone word `Spree` → `Connect Market`, but only when it is not part of an identifier. Use exactly this regex: `/(?<![\w@\-\/:.])Spree(?![\w\-:]|::)/`.
   
   This keeps `X-Spree-Api-Key`, `X-Spree-Seller-Id`, `@spree/sdk`, `Spree::Product`, `spree_api` and `spree+export://` **unchanged**. These are API contract names and must never be rewritten. Lowercase `spree` is never touched.
3. **MCP 401 message.** Prepend a module to `Spree::Api::V3::Admin::McpController` overriding the private method `refuse_unauthenticated`. Copy the original body exactly, changing only the `message:` to:

   `'Sign in to Connect Market to continue. Your client will offer that when it reads the challenge on this response. An API key is not accepted here — an agent acts for a person and carries that person's own permissions.'`

   Keep the header, `code` and status exactly as the original. Mark the method `private` in your module.
4. **Discovery.** Prepend a module to `Spree::Api::V3::DiscoveryController` that overrides the action that renders the discovery JSON (read the controller to find its name, probably `index` or `show`). Easiest safe way: call `super`, then if `response.body` is JSON, parse it, replace string values with `ConnectMarket::Branding.rebrand`, and set `response.body` again. Write a small recursive helper `ConnectMarket::Branding.rebrand_json(obj)` for hashes, arrays and strings. Also replace any `https://spreecommerce.org...` URL value with `https://market.cnt.me`.
5. **Docs links.** `Spree::Api::V3::ServiceLinks::DOCS_URL` and `AGENT_DOCS_URL` are frozen constants. Do not reassign them. Find where they are used in `service_links.rb`, override those methods the same way (call super, rewrite the URL to `https://market.cnt.me`). If the constants are only used inside a method that builds a Link header, prepend that method and replace `spreecommerce.org/docs/...` values with `https://market.cnt.me`.
6. **Protected-resource metadata.** Prepend to `Spree::Api::V3::Oauth::MetadataController` overriding `show`: call `super`, then rewrite `resource_documentation` in the JSON body to `https://market.cnt.me`.

Every module method must call `super` where the step says so. Do not copy whole controllers.

## Step 3 — locale overrides

For every key found in step 1.6 whose English value names Spree, add the same key path to `config/locales/connect_market.en.yml` with the value rewritten (Spree → Connect Market; delete sentences about upgrading Spree, open source or GitHub). Add the same keys in Russian to `connect_market.ru.yml` under `ru:`. Keep YAML key paths identical to the originals (`en: spree: ...`). Our app's locales load after the engines', so ours win.

## Step 4 — error pages

Create the three static pages in Russian. Each one has:
- `<html lang="ru">`, `<meta charset="utf-8">`, and `<title>` such as "Страница не найдена — Connect Market";
- the inline SVG mark from `deploy/connect-market/brand/mark.svg`;
- the text "Connect Market", a heading, one sentence, and a link "На главную" to `/`.

Headings:
- 404: «Страница не найдена»
- 422: «Запрос отклонён»
- 500: «Что-то пошло не так»

Styling: inline `<style>`, system font, centred, no external resources.

## Step 5 — rake task

Create `lib/tasks/connect_market_brand.rake`:

```ruby
namespace :connect_market do
  desc 'Apply the Connect Market brand to the default store (name, SEO, logos)'
  task brand: :environment do
    store = Spree::Store.default
    brand_dir = Rails.root.join('lib/connect_market/brand')
    store.update!(
      name: 'Connect Market',
      seo_title: 'Connect Market',
      meta_description: 'Connect Market — маркетплейс товаров от проверенных продавцов.'
    )
    # attach logos (see below)
    puts "Branded store #{store.prefixed_id}"
  end
end
```

Then attach `logo-dark-text.png` to `store.logo` and to `store.mailer_logo`, but only if the store responds to those attachments (`store.respond_to?(:logo)`). Use `io: File.open(path), filename:, content_type: 'image/png'`. Before writing this, check the attribute names in `spree/core/app/models/spree/store.rb`. Do not set `mail_from_address`.

## Step 6 — spec

Create `spec/requests/connect_market/branding_spec.rb`:
1. `POST /api/v3/admin/mcp` with a JSON-RPC body and no token returns 401; `response.parsed_body.dig('error','message')` does not include "Spree" and includes "Connect Market".
2. The discovery endpoint (find its path in `spree/api/config/routes.rb`) responds 200; `response.body` does not include `spreecommerce` or `Spree Commerce`, and **does still include `X-Spree-Api-Key`** (the header name is an API contract and must survive the rebrand).
3. `GET /api/v3/oauth/protected-resource/admin` does not include `spreecommerce`.
4. `ConnectMarket::Branding.rebrand('Spree Commerce and Spree admin')` equals `'Connect Market and Connect Market admin'`; `rebrand('Send X-Spree-Api-Key, see Spree::Product, @spree/sdk, this Spree store')` equals `'Send X-Spree-Api-Key, see Spree::Product, @spree/sdk, this Connect Market store'`.
5. `Spree::Mcp::Server.for(context).name` is `'connect-market-admin'`. Build the context with `Spree::AgentTools::Context.new(store: store, user: create(:admin_user), granted_scopes: [])`; check the real constructor in `spree/core/lib/spree/agent_tools/context.rb` and adapt. If building a context is too hard, skip this case and say so in NOTES.
6. The rake task: `Rails.application.load_tasks` once, then `Rake::Task['connect_market:brand'].invoke`; the store name becomes `Connect Market`.
7. `public/404.html` contains "Connect Market" and not "Spree".

Run `deploy/connect-market/server/script/vps-rspec.sh t02 spec/requests/connect_market`, then the full suite: `deploy/connect-market/server/script/vps-rspec.sh t02`.

## Checklist

- [ ] No file under `spree/` changed.
- [ ] MCP name, title, instructions and the 401 message say Connect Market.
- [ ] Discovery and protected-resource metadata contain no Spree or spreecommerce.
- [ ] Locale overrides exist in en and ru for every Spree-named value found.
- [ ] Error pages and favicon exist.
- [ ] Rake task brands the store and attaches logos.
- [ ] compose.yml and env.example have `SPREE_UPDATE_CHECK_DISABLED`.
- [ ] Spec passes; full suite passes.
