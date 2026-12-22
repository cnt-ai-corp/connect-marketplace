# ТЗ seller-sites-3: заказ с сайта продавца в маркетплейсе
Статус: в работе
Исполнитель: haiku

## Цель
Endpoint `POST /api/v3/store/connect/orders` создаёт настоящий заказ (status `placed`), который продавец видит у себя. Оплату продавец получает сам, вне маркетплейса.

## Контекст (проверено на рабочей базе с откатом)
Эта последовательность работает без адреса и способа доставки: заказ `placed`, `payment_status` `authorized`, остаток зарезервирован, отмена продавцом возвращает его, отгрузка проходит:
```ruby
result = Spree.order_create_workflow.call(store:, params: { channel_id: site.channel.prefixed_id, email:, items:, customer_note:, metadata: })
order = result.value
order.rebuild_fulfillments!
order.save!
order.recalculate_totals!
order.payments.create!(payment_method:, amount: order.total, status: 'pending')
Spree.order_complete_workflow.call(order:, payment_pending: true, notify_customer: false)
```
- Почта: `ConnectId::SyntheticEmail.for("chat-#{SecureRandom.uuid}")`, письма на такие адреса не уходят.
- Способ оплаты: `Spree::PaymentMethod::Check`, `active: true`, `storefront_visible: false`, `capture_method: 'manual'`. Без `manual` продавец не сможет отгрузить.
- Образцы: `app/controllers/connect_market/store_sites_controller.rb`, `app/models/connect_market/seller_site.rb`, миграция `db/migrate/20261222100000_create_connect_seller_sites.rb`, спек `spec/requests/connect_market/seller_sites_spec.rb`.

## Зона ответственности
Пути от `deploy/connect-market/`. Можно менять и создавать:
- `server/db/migrate/20261222120000_create_connect_site_orders.rb`, `server/db/schema.rb` (только новая таблица и версия);
- `server/app/models/connect_market/site_order.rb`, `server/app/models/connect_market/seller_sites/{place_order,block_transfer}.rb`, `server/app/models/connect_market/seller_site.rb` (только связь);
- `server/app/controllers/connect_market/store_site_orders_controller.rb`, `server/config/routes.rb`;
- `server/config/initializers/connect_market_seller_sites.rb`, файлы `server/config/locales/connect_market*.yml`;
- `server/app/agent_tools/connect_market/seller_tools/list_orders.rb`;
- `server/spec/requests/connect_market/site_orders_spec.rb`, `server/spec/requests/connect_market/seller_mcp_spec.rb`;
- `docs/mcp/sellers.ru.md`, `docs/developers/storefront-sdk.ru.md`.
Остальное только читать. Нужен другой файл — стоп, сообщить.

## Шаги
1. Таблица `connect_site_orders`: `seller_site_id` (bigint, not null, foreign key на `connect_seller_sites`), `reference` (string, not null), `order_id` (bigint, null), `messenger` (string, not null), timestamps. Уникальный индекс `[seller_site_id, reference]`, индекс `order_id`. Тип id сверить с миграцией-образцом.
2. Модель `ConnectMarket::SiteOrder`: связи с сайтом и `Spree::Order` (optional); `reference` соответствует `/\A[A-Z0-9-]{6,20}\z/`; `messenger` из `%w[whatsapp telegram]`.
3. `PlaceOrder.call(site:, reference:, messenger:, items:)`:
   - `items`: от 1 до 50 строк `{ variant_id, quantity }`; quantity — целое 1..99; повтор `variant_id` — ошибка. Из каждой строки брать ТОЛЬКО эти два ключа: workflow умеет принимать ручную цену, её пропускать нельзя.
   - Каждый вариант принадлежит товару `site.seller`, товар активен и опубликован на `site.channel`. Иначе ошибка, без раскрытия чужих данных.
   - Сначала занять ссылку: создать `SiteOrder` без заказа. `RecordNotUnique` или ошибка уникальности: если у найденной записи есть заказ, вернуть его; если заказа нет и запись моложе 2 минут, вернуть «в обработке»; если старше, удалить её и занять заново один раз.
   - Выполнить последовательность из «Контекста». `customer_note`: `"Сайт #{site.domain}, #{reference}, WhatsApp"` или `Telegram`. `metadata`: `{ 'source' => 'seller_site', 'reference' => reference }`.
   - После `rebuild_fulfillments!`: если отгрузок нет, это ошибка.
   - При любой ошибке и любом исключении после создания черновика: удалить черновик заказа вместе с его строками (проверь в модели, как это делается, и подтверди спеком), удалить `SiteOrder`, исключение передать дальше. Размещённый (`completed?`) заказ не удалять никогда.
   - Не оборачивать всё в одну транзакцию: события заказа должны уходить после фиксации.
   - Способ оплаты «Оплата продавцу напрямую» находить по store, типу и имени, при отсутствии создавать. Проверь, что гонка двух созданий не ломает заказ.
4. Контроллер `create`: сайт определяется так же, как в `StoreSitesController` (по каналу ключа, иначе 404). Свой лимит частоты: 60 в минуту на ключ (`rate_limit` с `name:`; образец — `spree/api/app/controllers/spree/api/v3/base_controller.rb`). Ответы: 201 `{ data: { number, reference, total, currency } }`; повтор той же ссылки 200 с теми же данными; «в обработке» 202 `{ data: { reference } }`; неверные данные и нехватка товара 422 через `render_error`. `total` — строка. Данные покупателя и id заказа не отдавать.
5. Маршрут рядом с `connect/site` магазина.
6. `BlockTransfer`: на хук `:validate` workflow `Spree::SellerTransfers::Create` (`spree/core/app/workflows/spree/seller_transfers/create.rb`). Если для `order` есть `ConnectMarket::SiteOrder`, перевод продавцу не создаётся: деньги маркетплейс не получал. Точное имя хука и способ отказа возьми из `spree/core/lib/spree/workflow.rb` и реестра `Spree.hooks`. Обработчик события отгрузки при этом не должен падать с исключением: проверь подписчика, который вызывает этот workflow.
7. `list_orders`: отдавать `id, number, status, payment_status, fulfillment_status, customer_note, total` и дату размещения; имена полей взять из `spree/api/app/serializers/spree/api/v3/seller/order_serializer.rb`. Поля, которых там нет, убрать. В описании инструмента сказать, что `customer_note` заказа с сайта содержит код из сообщения в чате.
8. Документация: продавцу — как найти заказ по коду из чата, отменить его (остаток вернётся) и отгрузить; разработчику — запрос и ответы endpoint. Простой русский язык, без слова Spree в тексте.

## Тесты — написать
1. Заказ создан: 201, `placed`, продавец и канал сайта, остаток зарезервирован, цена взята из базы при переданных в строке `price`/`unit_price`.
2. Та же ссылка второй раз, в том числе с другим мессенджером: 200, тот же номер, заказ один.
3. Чужой товар; товар не на канале сайта; quantity 0, 100, "2.5"; 51 строка; пустой список; неверная ссылка; неверный мессенджер: 422, заказов и `SiteOrder` нет.
4. Остатка не хватает: 422, черновика нет, та же ссылка потом работает.
5. Ключ без сайта: 404.
6. Исключение внутри завершения: черновика и `SiteOrder` не остаётся.
7. Продавец видит заказ через `GET /api/v3/seller/orders` вместе с `customer_note`; отмена через Seller API возвращает остаток.
8. Отгрузка заказа с сайта проходит, `Spree::SellerTransfer` не создаётся; для обычного заказа хук ничего не меняет.
9. Скрытый способ оплаты не виден покупателям на витрине.
10. MCP `list_orders` отдаёт новые поля.
Помни: `create(:product)` сам публикует товар на основном канале; ошибки MCP — обычный текст (`call_tool_error`).

## ✅ Делать
- [ ] `ruby -c` каждого изменённого файла и `ruby -ryaml` для локалей — тесты запустит оркестратор в CI
- [ ] ключи локалей добавить во все языки, где есть соседние ключи `seller_sites`

## ❌ Не делать
- [ ] не менять `spree/` и `packages/` — это upstream
- [ ] не коммитить, не пушить, не запускать `vps-rspec.sh` — сервер недоступен
- [ ] не писать телефоны, ключи и локальные пути — репозиторий публичный

## Стоп-условие
Код противоречит ТЗ или нужен файл вне зоны — остановись и сообщи.

## Отчёт
Чеклист шагов, тестов и запретов с доказательством, `git status --porcelain`, отклонения, путь worktree.
