# ТЗ installments-2a: таблицы, граница и проверки рассрочки
Статус: в работе
Исполнитель: haiku
Сначала прочитать `installments-0-contract.md`.

## Цель
Таблицы, модели, граница со шлюзом, условия доступности. Способ оплаты и вебхук пишет ТЗ 2b позже.

## Зона ответственности (пути от `deploy/connect-market/server/`)
- `db/migrate/20261222130000_create_connect_installments.rb` (все четыре таблицы), `db/schema.rb` (только новые таблицы, их внешние ключи и версия);
- `app/models/connect_market/installments.rb`, `app/models/connect_market/installments/{client,account,category_code,operation,site_request,availability,fingerprint,request_builder}.rb`;
- `lib/tasks/connect_market_installments.rake`, `spec/support/fake_installments_client.rb`, `spec/models/connect_market/installments/{account,category_code,availability,fingerprint,request_builder,fake_client}_spec.rb`.
Остальное только читать. `ConnectMarket::SingleSeller` пишет параллельное ТЗ 1: вызывать по контракту, файл не создавать.

## Шаги
1. Миграция и модели. Образец `db/migrate/20261222120000_create_connect_site_orders.rb`. Тип id у FK сверить с `db/schema.rb`. `Account#usable?` → `approved?` статус, `enabled`, есть `merchant_id`.
2. `Client` дословно по контракту.
3. `Fingerprint`: SHA256 от отсортированных строк `[variant_id, quantity, price]`, плюс `delivery_total`, `discount_total`, `total`, `currency`, `total_applied_store_credit`, `gift_card_id`. Числа в виде строки с двумя знаками.
4. `RequestBuilder.call(purchase, account:, return_url:)` → `request` из контракта. Суммы копейками без float. Если строки, доставка и скидка не складываются в `total` (налог сверх цены, сборы), поднять `GatewayError`.
5. `Availability`: порядок причин как в контракте. Категория: у каждого товара все его категории, у которых есть код (сама или ближайший предок), дают ровно один код; иначе `:category`. Валюта только RUB. `client.nil?` → `:not_configured`.
6. Rake: `connect_market:installments:category[permalink,code]`, `connect_market:installments:account[seller_id,merchant_id,status]`.
7. Тестовый клиент по контракту. Проверь, что `spec/rails_helper.rb` загружает `spec/support`; если нет, спеки подключают файл через `require_relative`.

## Тесты
1. `Availability`: каждая причина отдельно и случай, когда всё в порядке.
2. Коды: сам раздел, ближайший предок, два разных кода → отказ, неизвестный код не сохраняется.
3. Отпечаток меняют: количество, цена, замена товара на другой той же цены, доставка, скидка, баланс магазина. Порядок строк не меняет.
4. `RequestBuilder`: копейки целые; доставка и скидка; сумма не сошлась → ошибка.

## Готово, когда
`ruby -c` каждого файла → `Syntax OK`; `git status --porcelain` только из зоны.
