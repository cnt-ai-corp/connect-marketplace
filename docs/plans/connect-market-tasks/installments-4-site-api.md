# ТЗ installments-4: рассрочка с сайта продавца, серверная часть
Статус: в работе
Исполнитель: haiku
Сначала прочитать `installments-0-contract.md`.

## Зона ответственности (пути от `deploy/connect-market/`)
- `server/app/models/connect_market/seller_sites/{site_lines,start_installment,place_order}.rb`, `server/app/controllers/connect_market/store_site_installments_controller.rb`, `server/config/routes.rb` (две строки рядом с `connect/orders`), `server/config/locales/connect_market_site_installments.{ru,en}.yml` (новые), `server/config/initializers/filter_parameter_logging.rb` (добавить `:contact`);
- `server/spec/requests/connect_market/site_installments_spec.rb`; `docs/developers/storefront-sdk.ru.md`.

## Шаги
1. Проверку строк (`validated_lines`, `sold_variant`, `listed_on_site?`) из `place_order.rb` вынести без изменения поведения в `SiteLines.call(site:, items:)`. `PlaceOrder::Error` и тексты прежние, спеки `site_orders_spec.rb` не менять.
2. `POST /api/v3/store/connect/installments`, тело `{ key, items, contact: { name, phone, address, comment } }`. `key` — UUID от браузера, один на попытку. `name` 2–100 знаков; `phone` после удаления пробелов, скобок и дефисов: необязательный `+` и 10–15 цифр; `address` 5–300; `comment` до 500, необязателен. Управляющие символы удалить.
3. `StartInstallment`: заявка `SiteRequest` (token `SecureRandom.urlsafe_base64(32)`). Тот же `key` и та же корзина → та же операция; заявка без заказа моложе 2 минут → 202. Черновик по образцу `PlaceOrder#place` до создания платежа; `metadata: { 'source' => 'seller_site_installment' }`; `customer_note`: `"Сайт <домен>, рассрочка. Имя: …. Телефон: …. Адрес: …. Комментарий: …"`. Затем записать `order_id` в заявку и вызвать `gateway.create_payment_session(order:)`: резерв и адрес возврата делает он. Черновик не размещать. Записать id операции в заявку.
   Любая ошибка `create_payment_session` → удалить сессию, черновик и заявку; ошибка шлюза → 503, остальное → 422. Повтор с тем же `key` начинает заново. Заявка старше 2 минут без операции → удалить её с черновиком и начать заново.
4. Ответ 201: `{ data: { token, redirect_url, total, currency } }`. 404 без сайта; 422 с понятным текстом; лимит 60 в минуту, как у `store_site_orders_controller.rb` (ключ один на всех покупателей, по IP ограничивает сам сайт), и 5 открытых операций на один `phone` за час (телефон искать по SHA256 в `Rails.cache`, сам номер в кэш не писать).
5. `GET /api/v3/store/connect/installments/:token` → `{ data: { status, order_number, total, currency } }`. `status`: `waiting | finishing | completed | declined | checking`, из `Operation.state`, работает и после удаления черновика. Если операция открыта и `last_checked_at` старше 5 секунд, вызвать `Sync`; `Unavailable` не ошибка. Чужой сайт и неизвестный токен → одинаковый 404. Имя, телефон, адрес, id и причину отказа не отдавать. `order_number` только при `completed`.
6. `GET /api/v3/store/connect/installments/availability` → `{ data: { available: true|false } }` для сайта: кабинет включён, клиент настроен и режим `live`, либо режим `test` и верный заголовок `X-Connect-Installments-Preview`. `POST` проверяет то же и ставит заявке `test_buyer: true`, когда заголовок верный. Ответ на неверный код такой же, как без кода. Ответ зависит от заголовка, поэтому `Cache-Control: no-store`.
7. `filter_parameter_logging.rb`: добавить `:contact`, чтобы имя, телефон и адрес не попадали в логи.

## Тесты
Черновик не виден продавцу до `completed`; после `completed` заказ `placed`, виден продавцу вместе с контактом; цена из базы; двойной запрос даёт одну операцию; чужой товар, плохой телефон, нехватка остатка → 422 и ничего не осталось; заказ через WhatsApp с теми же товарами во время подписи не трогает рассрочку; статус по чужому токену 404; контактов в ответе нет; сайт без рассрочки → `available: false` и 422 при попытке.

## Готово, когда
`ruby -c` → `Syntax OK`; `git status --porcelain` только из зоны.
