# ТЗ: сервер отдаёт сайту ссылку для QR-кода, срок и незаконченное оформление
Статус: в работе
Исполнитель: implementer (haiku)

## Цель
`GET /api/v3/store/connect/installments/:token` говорит сайту, что показать: QR-код, «срок вышел» или «оформление не закончено».

## Контекст
Папка `deploy/connect-market/server/`.
- `store_site_installments_controller.rb`: `state_payload` (ответ), `continue_url` (образец проверки ссылки), `STATUSES`.
- `installments/qr_code.rb`: `QrCode.enabled?` и `QrCode.apply`. Ключи `qr_url` и `awaiting_customer` лежат в `payment_session.external_data` только при включённом показе.
- `seller_sites/start_installment.rb`, `cancel_replaced!`: на `signed` всегда отвечает `previous_in_progress`. Шлюз же разрешает отменить договор, который ждёт действия покупателя (`http_client.rb`, `replaceable?`).

## Пять правил QR и слабой связи
- Одно действие: чтение состояния того же договора. Инструмента MCP нет намеренно: договор подписывает сам покупатель.
- Ссылка и QR-код: `continue_url` и `qr_url` берутся из ответа шлюза как есть, одна не подставляется вместо другой.
- Связь: шлюз не ответил — отдаём последнее известное состояние, как сейчас.
- Повтор: чтение ничего не меняет. Замена договора остаётся с ключом, новый создаётся только после подтверждённой отмены.
- Секретов нет: ссылку не пишем в журнал и отчёты об ошибках.

## Зона ответственности
- `app/controllers/connect_market/store_site_installments_controller.rb`
- `app/models/connect_market/seller_sites/start_installment.rb`
- `spec/requests/connect_market/site_installments_spec.rb`

## Шаги
1. `state_payload` получает три новых поля, прежние не меняются:
   - `expired`: `true`, если `operation.state == 'expired'`, иначе `false`. Поле `status` для такого договора остаётся `declined`: старый сайт не знает другого значения.
   - `awaiting_customer`: `true`, если `operation.state == 'signed'` и `external_data['awaiting_customer'] == true`, иначе `false`.
   - `qr_url`: строка или `nil` по шагу 2.
2. Приватный `qr_url(operation)`. Строка возвращается, только если всё верно: `ConnectMarket::Installments::QrCode.enabled?`; есть сессия; состояние `open`, либо `signed` с `awaiting_customer`; `!session.expired?`; значение — строка и начинается с `https://`. Иначе `nil`.
3. `continue_url` работает и для `signed` с `awaiting_customer`. Остальные условия прежние.
4. Проверку «signed и ждёт покупателя» вынеси в один приватный метод контроллера и используй в шагах 1–3.
5. `cancel_replaced!`: `signed` с `external_data['awaiting_customer'] == true` идёт в `cancel_open!`, как `open`. Любой другой `signed` и `review` — прежняя ошибка.

## Тесты — написать
Переменную окружения ставь так же, как в `spec/models/connect_market/installments/qr_code_spec.rb`.
1. Показ выключен → `qr_url` равен `nil`, `awaiting_customer` и `expired` равны `false`.
2. Включён, договор открыт → `qr_url` равен ссылке шлюза, `continue_url` равен своей ссылке, они разные.
3. Срок сессии вышел → `qr_url` и `continue_url` равны `nil`.
4. Ссылка `http://` → `qr_url` равен `nil`.
5. Договор `expired` → `status` `declined`, `expired` `true`.
6. `signed` и ждёт покупателя → `status` `finishing`, `awaiting_customer` `true`, обе ссылки есть.
7. `signed` без этого признака → `awaiting_customer` `false`, обе ссылки `nil`.
8. `replaces` с договором `signed`, который ждёт покупателя → прежний отменён, новый создан.
9. `replaces` с обычным `signed` → 422, новый не создан.
Тесты 2, 5, 6 и 8 должны падать до правки.

## ✅ Делать
- [ ] запуск: скрипт запуска тестов из задания оркестратора, `spec/requests/connect_market/site_installments_spec.rb`

## ❌ Не делать
- [ ] не менять `STATUSES`, `QrCode`, `Gateway`, `HttpClient`, `Sync`
- [ ] не коммитить и не пушить

## Стоп-условие
Шаг противоречит коду или нужен файл вне зоны → остановись и сообщи.

## Готово, когда
- файл тестов → 0 failures; `git status --porcelain` показывает только три файла зоны

## Отчёт
Чеклист всех пунктов с доказательствами, изменённые файлы, отклонения, что не сделано. Сжато.
