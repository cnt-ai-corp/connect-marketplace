# T32 — Russian names for the records every new store gets

Read `README.md` in this folder first. Design: `docs/plans/connect-market-russian.md`.

Run specs with `/private/tmp/claude-501/s/333841146660/scratchpad/local-rspec.sh /Users/zurabmagomadov/projects/connect-marketplace [spec paths]` (local Docker), **not** with `vps-rspec.sh`.

## Goal

A rake task that gives Russian names to the records created with the store, only where the text is still the original English, and that can undo itself.

## You own these files

Create: `deploy/connect-market/server/lib/connect_market/russian_store_data.rb`, `deploy/connect-market/server/lib/tasks/connect_market_russian.rake`, `deploy/connect-market/server/spec/tasks/connect_market_russian_spec.rb`.

## Context

- Production has one store. Its `default_locale` is `ru`, so the base column holds the Russian text. No rows exist in the translation tables.
- Policies build their slug from the name. The slug is in public links: it must not change. That is why the task uses `update_columns` (plus `updated_at`), never `save`.
- Text comes from the seeds in `spree/core/app/services/spree/seeds/` and `spree/core/app/services/spree/stores/provision_defaults.rb`. Saved report names and descriptions are `spree.reporting.seeds.<key>.{name,description}` in `spree/core/config/locales/en.yml`.

## Work

1. A frozen map `model class name → column → { English => Russian }`:

| Model | Values |
| --- | --- |
| `Spree::Channel` name | Online Store → Интернет-магазин; Wholesale → Опт |
| `Spree::CustomerGroup` name | Wholesale → Опт |
| `Spree::DeliveryMethod` name | Standard → Стандартная доставка; International Shipping → Международная доставка; Store Pickup → Самовывоз; Digital Delivery → Электронная доставка |
| `Spree::DeliveryProfile` name | General → Основной; Digital → Цифровые товары |
| `Spree::DeliveryZone` name | Domestic → По стране; International → Другие страны |
| `Spree::DeliveryZone` description | Everywhere else → Все остальные страны; Russian Federation → Россия |
| `Spree::PaymentMethod` name, description | Store Credit → Баланс магазина |
| `Spree::TaxCategory` name | Default → Основная; Non-taxable → Без налога |
| `Spree::ProductType` name | Default → Обычный товар; Digital → Цифровой товар |
| `Spree::ReturnReason` name | Accidental order → Заказано по ошибке; Better price available → Нашлась цена ниже; Damaged/Defective → Повреждён или с браком; Different from description → Не соответствует описанию; Different from what was ordered → Прислали не тот товар; Missed estimated delivery date → Не доставлен в срок; Missing parts or accessories → Не хватает деталей или аксессуаров; No longer needed/wanted → Больше не нужен; Unauthorized purchase → Покупка без разрешения владельца |
| `Spree::ClaimReason` name | Arrived damaged → Пришёл повреждённым; Item not as described → Не соответствует описанию; Missing item from order → В заказе не хватает товара; Never arrived → Не доставлен; Wrong item sent → Прислали не тот товар |
| `Spree::OrderCancellationReason` name | Customer changed their mind → Покупатель передумал; Duplicate order → Повторный заказ; Order expired → Срок заказа истёк; Out of stock → Нет в наличии; Payment declined → Платёж отклонён; Staff error → Ошибка сотрудника; Suspected fraud → Подозрение на мошенничество |
| `Spree::RefundReason` name | Return processing → Обработка возврата; the order and shipment reasons → Заказ отменён, Отправление отменено (take the exact English from the constants in `refund_reason.rb`). T30 teaches the server to find the Russian names |
| `Spree::CommissionRate` name | Marketplace default → Комиссия маркетплейса |
| `Spree::StockLocation` name | Shop location → Основной склад |
| `Spree::PackageType` name | Shipping box → Коробка для отправки |
| `Spree::TaxExemptionReason` name | Agricultural → Сельское хозяйство; Charitable organization → Благотворительная организация; Educational institution → Образовательное учреждение; Government → Государственное учреждение; Manufacturing → Производство; Resale → Перепродажа |
| `Spree::Market` name | Russian Federation → Россия |
| `Spree::Policy` name | Terms of Service → Условия использования; Privacy Policy → Политика конфиденциальности; Returns Policy → Условия возврата; Shipping Policy → Условия доставки |
| `Spree::SavedReport` name, description | from the locale files: English value → Russian value of the same `spree.reporting.seeds` key, read with `I18n.t(..., locale:, fallback: false)`; skip a key without Russian. Only rows with `seeded: true` |

2. API keys and roles are technical names: leave them.
3. `ConnectMarket::RussianStoreData.new(store).apply` runs in one transaction, scoped to the store (check each model: some have no `store_id` and are reached through an association), changes only rows whose value equals the English text exactly, and returns a list `{ model:, id:, column:, from:, to: }`. When the Russian name already exists in the same scope of a unique index, skip the row and report it.
4. `#revert(list)` puts `from` back where the value still equals `to`.
5. Rake tasks: `connect_market:russian_data` prints one line per change and at the end one line `REVERT <json>`. With `DRY_RUN=1` it changes nothing. `connect_market:russian_data_revert` reads the JSON from the environment variable `CHANGES`. The task stops with a clear message when `store.default_locale` is not `ru`.
6. After the changes touch the store (`store.touch`) so cached pages refresh. Check how policies, delivery methods and channels are cached (`cache_key`, `touch`) and report if this is not enough.

## Tests

1. English rows become Russian; a second run changes nothing.
2. A row the merchant renamed stays.
3. A policy's slug stays.
4. Another store's rows stay.
5. `DRY_RUN` changes nothing. Revert restores everything, but not a row changed since.
6. A saved report that is not `seeded` stays.
7. A store with English as its default language: nothing changes.

## Acceptance

The spec passes and the whole app suite passes. No new RuboCop offences.

## Forbidden

`spree/`, files of other tasks, commits, production.
