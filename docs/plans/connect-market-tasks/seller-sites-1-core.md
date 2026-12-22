# ТЗ seller-sites-1: модель «сайт продавца», хуки и API
Статус: принято
Исполнитель: haiku

## Цель
Код Ruby по контракту `docs/plans/connect-market-seller-sites.md` (разделы Table, Ruby, Seller API, Store API). Имена, поля и коды ошибок брать оттуда дословно.

## Контекст
- Образцы: `deploy/connect-market/server/app/models/connect_market/seller_api_key.rb`, `app/controllers/connect_market/seller_api_keys_controller.rb`, миграция `db/migrate/20261207100000_create_connect_seller_api_keys.rb`, spec `spec/requests/connect_market/seller_api_keys_spec.rb`.
- Публикация: `channel.add_products(id)`, `channel.remove_products(id)`; категории — `Spree::Channel.where(id: …).publish_records(Spree::Category, ids)` (`spree/core/app/models/spree/channel.rb`).
- `Spree::Products::Propose` (`spree/core/app/workflows/spree/products/propose.rb`) вызывает хук `after_propose` в транзакции, затем приватный `auto_approve?`. `Approve#list_on_default_channel` не трогает товар, у которого уже есть публикация. Регистрация хука: `Spree.hooks.register('products.propose.after_propose', 'Имя::Класса')`; обработчик — класс с `call(context)`, `context.product` — товар. Образец: `spree/core/lib/spree/core/engine.rb:156`.

## Зона ответственности (от `deploy/connect-market/server/`)
Создать: `db/migrate/20261222100000_create_connect_seller_sites.rb`, `app/models/connect_market/seller_site.rb`, `app/models/connect_market/seller_sites/{provision,save_section,publish_on_site,site_approval}.rb`, `app/controllers/connect_market/{seller_sites,seller_site_sections,seller_product_placements,store_sites}_controller.rb`, `config/initializers/connect_market_seller_sites.rb`, `spec/models/connect_market/seller_site_spec.rb`, `spec/requests/connect_market/seller_sites_spec.rb`.
Изменить: `db/schema.rb` (новая таблица, её внешние ключи и номер версии), `config/routes.rb`, `config/locales/connect_market.{ru,en}.yml`.

## Шаги
1. Миграция, схема, модель, `Provision`, `SaveSection` по контракту. Slug раздела: `[a-z0-9-]+`, до 60 символов.
2. `PublishOnSite.call(context)`: у продавца товара есть активный сайт и на его канале нет публикации товара → `site.channel.add_products(product.id)`, затем `product.product_publications.reset`.
3. `SiteApproval` — модуль для `Spree::Products::Propose.prepend`, метод `auto_approve?` (private): `super || site_product?`. `site_product?` истинно, только если выполнено всё: у продавца активный сайт; у товара нет публикаций на других каналах (или у сайта `marketplace_auto_publish`); последняя завершённая отправка товара (все `submissions`, кроме текущей `pending`) не имеет статуса `rejected`.
4. Инициализатор: регистрация хука один раз и `prepend` в `to_prepare` с проверкой `ancestors.include?`.
5. Контроллеры наследуют `Spree::Api::V3::Seller::BaseController`; `scoped_resource :seller_profile` для сайта, `:products` для разделов и размещения. Проверить, что `PUT` и `DELETE` требуют `write_products`. Каждый поиск — от `current_seller`: чужой товар или раздел → 404.
6. `PUT placement` в одной транзакции. `own_site: false` снимает с канала сайта, `marketplace: false` — с основного канала. Поле не передано → не менять.
7. `StoreSitesController` наследует `Spree::Api::V3::Store::BaseController`; сайт ищется по каналу, привязанному к самому ключу, а не по заголовку: ключ без привязанного канала → 404.
8. Тексты ошибок — в оба файла локалей.

## Тесты — написать
1. Товар продавца с сайтом после `Spree.product_propose_workflow.call` активен, есть на канале сайта, нет на основном канале.
2. Продавец без сайта: товар остаётся `proposed`.
3. Ранее отклонённый товар и товар, стоящий на основном канале, остаются `proposed`.
4. Store API с ключом канала сайта отдаёт только товары этого сайта; с ключом без канала товара сайта нет.
5. `GET/PATCH site`: слияние, удаление через null, ошибка на неизвестный ключ и плохой номер; `marketplace_auto_publish` через PATCH не меняется.
6. Разделы: создать, переименовать, удалить; товар остаётся. Чужой раздел и чужой товар → 404.
7. `marketplace: true` → 422 `marketplace_needs_staff`; с `marketplace_auto_publish` → проходит.
8. Ключ `csk_` только с `read_products` → 403 на PUT.
9. `GET /store/connect/site`: 200 с ключом сайта, 404 с обычным.

## ❌ Не делать
- [ ] не менять `spree/`, `packages/`, `client_site/`, `app/agent_tools`, `docs/` — чужие зоны
- [ ] не коммитить, не пушить, не обращаться к бою

## Готово, когда
- из корня worktree `deploy/connect-market/server/script/vps-rspec.sh sites-core spec/models/connect_market spec/requests/connect_market` → 0 failures (запускать в фоне: очередь на сервере)
- `git status --porcelain` показывает только файлы зоны

## Отчёт
Чеклист шагов и тестов с доказательством одной строкой, итог spec, отклонения, путь worktree.
