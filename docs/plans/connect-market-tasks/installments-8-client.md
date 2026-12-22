# ТЗ installments-8: клиент рассрочки и подключение магазина
Статус: ждёт installments-2b и 2c
Исполнитель: haiku
Сначала прочитать `installments-0-contract.md`, затем описание API, путь дан в задании. Его правила главнее догадок. Методов на сервере ещё нет: проверять только на подставленных HTTP-ответах.

## Зона ответственности (пути от `deploy/connect-market/server/`)
- `app/models/connect_market/installments/{http_client,connection,connection_request,account,availability}.rb`, `app/controllers/connect_market/seller_installment_connections_controller.rb`, `config/routes.rb` (строки подключения), `config/initializers/connect_market_installments_client.rb`, `config/locales/connect_market_installment_connection.{ru,en}.yml`, `config/initializers/filter_parameter_logging.rb`;
- `db/migrate/20261222140000_add_connect_installment_connections.rb`, `db/schema.rb`;
- `spec/models/connect_market/installments/{http_client,connection}_spec.rb`, `spec/requests/connect_market/installment_connections_spec.rb`;
- `.github/workflows/connect-cloud-deploy.yml`: `CONNECT_INSTALLMENTS_API_URL`, `CONNECT_INSTALLMENTS_PLATFORM_ID` (vars), `CONNECT_INSTALLMENTS_PLATFORM_SECRET` (secret), тем же способом, что `CONNECT_INSTALLMENTS_MODE`.

## Шаги
1. Миграция. `connect_installment_accounts`: `connection_id` уникальный null, `api_key` text null, `webhook_secret` text null, `mode` string default `test`. Таблица `connect_installment_connection_requests`: `seller_id`, `user_id`, `request_id` уникальный null, `state_digest` уникальный, `code_verifier` text, `expires_at`, `used_at` null. `encrypts` для `api_key`, `webhook_secret`, `code_verifier`, условие как в `spree/core/app/models/spree/webhook_endpoint.rb:14`, но без `deterministic`. Если ключа шифрования нет, подключение отвечает 503, открытым текстом ничего не сохранять.
2. `HttpClient < Client`. Счёт продавца находить самому: `create` по `merchant_id` из запроса, `fetch/cancel/fulfill` по `Operation.operation_id`, `verify_event` по `connectionId` из тела. Поля запроса и ответа по описанию API: `amount_minor` → `amount`, `shipping_minor` → `shippingAmount`, `discount_minor` → `discountAmount`, `order_reference` → `merchantReference`, `return_url` → `returnUrl`; `expires_in` не отправлять. Название товара обрезать до 200 знаков.
   Статусы: `open` → `open`, `processing` → `signed`, `completed`, `canceling`, `canceled`, `expired` → те же, незнакомый → `review`. `cancelable` ← `cancelable.allowed`, `reason` ← `cancelable.reason`.
   Отмена: 200 с `canceled` → `:canceled`; 202 → `:pending`; 409 `already_fulfilled` и `not_cancelable` → `:refused`. Выдача: 2xx → `:accepted`; 409 `invalid_state` → `:refused`.
   Сеть, таймаут, 429, 5xx и `retryable: true` → `Unavailable`; другое 4xx → `Refused`. Таймауты: соединение 3 с, чтение 10 с. Переадресации не выполнять. Адрес только `https`. Ключ, тело и заголовки в журнал и в текст исключений не писать.
   Библиотека: `Net::HTTP`, образец `app/models/connect_id/code_exchange_strategy.rb`.
3. `verify_event`: HMAC-SHA256 от `"<timestamp>.<исходное тело>"`, секрет счёта; заголовок `Connect-Signature` может нести несколько `v1=` через запятую; `secure_compare`; расхождение времени больше 300 секунд, нет счёта, битый JSON → `SignatureError`. Как заголовки доходят до `parse_webhook_event`, проверь в `spree/api/app/controllers/spree/api/v3/webhooks/payments_controller.rb`.
4. `Connection.start(seller:, user:)`: `state` и `code_verifier` через `SecureRandom.urlsafe_base64(48)`, challenge S256, заявка живёт 15 минут, в базе только SHA256 от `state`. `returnUrls`: `#{CONNECT_STOREFRONT_URL}/api/installments/return` и `https://<domain>/installment/result` активного сайта продавца. `webhookUrl`: `https://<SPREE_HOST>/api/v3/webhooks/payments/<prefixed id способа «Рассрочка»>`; способа нет → 503. Возвращает `authorizeUrl`, только `https`.
   `Connection.finish(...)`: заявка найдена по `state`, не истекла, не использована, `request_id` совпал, пользователь всё ещё участник продавца с правом менять профиль; отметить `used_at` до обмена под блокировкой; обменять код; записать счёт: `merchant_id`, `connection_id`, `mode`, ключи, `status: 'approved'`, `enabled: false`. Магазин уже подключён к другому продавцу → отказ, счёт не менять, выданное подключение отозвать.
5. Маршруты, права и ошибки как в `seller_sites_controller.rb`:
   - `POST /api/v3/seller/connect/installments/connection` → `{ data: { authorize_url } }`, запись профиля; ставит cookie `connect_installments` (`encrypted`, `HttpOnly`, `Secure`, `SameSite=Lax`, `path: /api/v3/seller/connect/installments`, 15 минут) со значением `state`. Образец cookie: `app/controllers/connect_id/seller_sessions_controller.rb`;
   - `GET /api/v3/seller/connect/installments/callback` → без токена продавца; `state` из адреса обязан совпасть с cookie: так чужую ссылку нельзя завершить в этом браузере. Затем переход в кабинет (`Spree::Sellers::PanelUrl`) с `?installments=connected|denied|failed`. Cookie удалить при любом исходе. `code` и `state` добавить в фильтр журнала, если их там нет;
   - `DELETE /api/v3/seller/connect/installments/connection` → отозвать у рассрочки, затем `status: 'none'`, `enabled: false`. Ключ и секрет стереть, только если нет операций не в конечном состоянии.
6. `Availability`: счёт с `mode != 'live'` в режиме `Audience.mode == 'live'` → `:closed`: тестовый магазин нельзя показать обычным покупателям.
7. Инициализатор: `Client.adapter = HttpClient.new`, только если заданы все три переменные; иначе nil.

## Тесты
Каждый код ответа и статус; незнакомый статус; ключ не попадает в исключение и журнал; подпись: верная, две подписи, неверная, старая, изменённое тело, чужое подключение; `state` чужой, истёкший, повторный, cookie нет; продавец потерял права до возврата; магазин занят другим продавцом; тестовый магазин закрыт в режиме `live`; отключение; без переменных рассрочка не настроена.

## Готово, когда
`ruby -c` → `Syntax OK`; YAML разбирается; `git status --porcelain` только из зоны.
