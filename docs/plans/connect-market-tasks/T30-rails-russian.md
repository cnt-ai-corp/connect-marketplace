# T30 — The server speaks Russian by default

Read `README.md` in this folder first. Design: `docs/plans/connect-market-russian.md`.

Run specs with `/private/tmp/claude-501/s/333841146660/scratchpad/local-rspec.sh /Users/zurabmagomadov/projects/connect-marketplace [spec paths]` (local Docker), **not** with `vps-rspec.sh`.

## Goal

Text without a request language, our own controllers' messages, and reasons created by the server are Russian.

## Context

- API requests already use the store's language (`ru`). `config/environments/production.rb:111` has `config.i18n.fallbacks = true`; Spree turns it into `[default_locale, :en]`.
- `config.i18n.default_locale` is `:en` today.
- English messages are written into our code: `app/controllers/connect_market/buyer_oauth_authorizations_controller.rb:46,59`, `seller_api_key_scopes_controller.rb:22`, `buyer_agent_apps_controller.rb:74,82`, `seller_api_keys_controller.rb:45`, `app/controllers/concerns/connect_market/seller_api_key_authentication.rb:32`. Look for others in `app/controllers` and `app/models` (validation messages, `errors.add` with a string, `connect_id/`).
- `Spree::RefundReason` looks reasons up by the constants `RETURN_PROCESSING_REASON`, `ORDER_CANCELED_REASON`, `SHIPMENT_CANCELED_REASON` (`spree/core/app/models/spree/refund_reason.rb`) and creates them when missing.
- MCP tool descriptions, the MCP sign-in text in `buyer_mcp_controller.rb:81` and `McpUnauthenticatedMessage` are read by AI clients: leave them in English.

## You own these files

Edit: `deploy/connect-market/server/config/environments/production.rb`, `config/locales/connect_market.en.yml`, `config/locales/connect_market.ru.yml`, the controllers and models listed above (messages only), specs that assert those messages.
Create: `config/initializers/connect_market_refund_reasons.rb`, `spec/lib/connect_market/russian_spec.rb`.
Not yours: `config/locales/spree.ru.yml` (written by the translation tool), `lib/` (T32).

## Work

1. `config.i18n.default_locale = :ru` in `production.rb`, before the fallbacks line, with a one-line comment. Tests and development keep English.
2. Move our messages to `connect_market.errors.*` keys in both YAML files. The English text stays the same, so existing specs pass. Keep codes and statuses.
3. In the initializer prepend to `Spree::RefundReason.singleton_class` so the three methods first look for the Russian name, then the English one, and create a missing reason with the Russian name **when `store.default_locale` is `ru`**; otherwise `super`. Names: «Обработка возврата», «Заказ отменён», «Отправление отменено». Follow the pattern of the existing initializers (`to_prepare`, do not prepend twice).

## Tests

1. Russian plurals pick the right form for 1, 2, 5 and 21 (store a key with `I18n.backend.store_translations` in the spec and clean up after).
2. An admin or seller API request in a store with `default_locale: 'ru'` and an invalid record returns a Russian validation message.
3. Each moved message is Russian under `ru` and unchanged under `en`.
4. Refund reasons: an existing English reason is found and not duplicated, a Russian one is found, a missing one is created in Russian for a Russian store and in English for an English store.

## Acceptance

The whole app suite passes. No new RuboCop offences. `git status` shows only your files.

## Forbidden

`spree/`, `packages/`, other tasks' files, commits, production.
