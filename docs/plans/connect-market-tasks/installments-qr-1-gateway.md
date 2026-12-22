# ТЗ: QR и занятый номер покупки, часть 1: шлюз
Статус: в работе
Исполнитель: implementer (haiku)

## Цель
Сервер маркетплейса понимает новые поля и ответы шлюза рассрочки: ссылку для QR-кода, признак «ждём покупателя» и отказ «номер покупки занят».

## Контекст
Все файлы в `deploy/connect-market/server/app/models/connect_market/installments/`.
- `http_client.rb`: `create`, `operation_from`, `exchange`, `refusal`. `client.rb`: `Client::Operation`.
- `gateway.rb`, `create_payment_session`: пишет `external_data: { 'redirect_url' => remote.url }` и создаёт `Operation`.
- `sync.rb`, `call`: читает договор и обновляет `operation`.
- Номер покупки (`merchantReference`) — `prefixed_id` корзины или заказа. Он не меняется, когда меняется состав.
- Скоро шлюз будет держать одну покупку на номер. Те же условия → `200` и прежний договор. Другие условия → `409`, код `reference_in_use`, прежний договор в поле `order` рядом с `error`.
- Зачем это нам: создание оборвалось без ответа, у нас договора нет, а в шлюзе он есть. Покупатель изменил корзину и получит `409`.
- Новые поля договора: `qrUrl` (строка, есть, пока договор можно оформить), `awaitingCustomer` (true/false). Сейчас шлюз их не присылает, код обязан работать и без них.

## Пять правил QR и слабой связи
- Одно действие: тот же договор. Инструмента MCP нет: договор подписывает сам покупатель.
- Ссылка и QR-код приходят от шлюза, мы их не собираем.
- Связь: обрыв при отмене или повторе → «исход неизвестен», ничего нового не создаётся.
- Повтор безопасен: у каждого запроса свой постоянный ключ.
- `qrUrl` не пишется в журнал и отчёты об ошибках.

## Зона ответственности
- `client.rb`, `http_client.rb`, `gateway.rb`, `sync.rb`, новый `qr_code.rb` в папке из контекста
- тесты `deploy/connect-market/server/spec/models/connect_market/installments/`: `http_client_spec.rb`, `gateway_spec.rb`, `sync_spec.rb`, новый `qr_code_spec.rb`
- `deploy/connect-market/server/spec/support/fake_installments_client.rb`

Нужен другой файл → стоп, сообщить.

## Шаги
1. `client.rb`: в `Client::Operation` добавить `qr_url` и `awaiting_customer` со значениями по умолчанию `nil` и `false` через `def initialize(qr_url: nil, awaiting_customer: false, **) = super`. Старые вызовы без этих полей должны работать.
2. `http_client.rb`, `operation_from`: `qr_url: data['qrUrl']`, если это строка с началом `https://`, иначе `nil`; `awaiting_customer: data['awaitingCustomer'] == true`.
3. `http_client.rb`, `create`: перейти на `exchange`. 2xx с хешем → `operation_from`. 2xx без хеша → `Unavailable`, как в `gateway_call`. `409` с кодом `reference_in_use` и хешем в `data['order']` → приватный `replace_order(connection, prior, body, idempotency_key)`. Остальное → `raise refusal(status, data)`.
4. `replace_order`: `prior = operation_from(data['order'])`.
   - Отменять можно, только если `prior.state == 'open'` или (`prior.state == 'signed'` и `prior.awaiting_customer`).
   - `prior.state == 'completed'` → `Client::Refused, 'installment purchase is already completed'`.
   - Любое другое состояние → `Client::Unavailable, 'previous installment order is still being processed'`.
   - Отмена: `POST` `order_path(prior.id)/cancel` ключом этого же подключения, `idempotency_key: "#{prior.id}-replaced"`. Ответ разобрать тем же кодом, что в `cancel`: вынести разбор в приватный метод `cancel_outcome(status, data)` и вызвать его из обоих мест. Не `:canceled` → `Client::Unavailable`.
   - После подтверждённой отмены один раз повторить создание с `idempotency_key: "#{idempotency_key}-again"`. Второй `409 reference_in_use` → `Client::Unavailable`. Цикла нет.
5. `qr_code.rb`: модуль `ConnectMarket::Installments::QrCode`. `enabled?` → `ENV['CONNECT_INSTALLMENTS_QR'] == '1'`. `apply(external_data, remote)` → новый хеш: прежние поля без `qr_url` и `awaiting_customer`; если `enabled?`, `remote.qr_url` есть и `remote.state` в `open` или `signed` → добавить `'qr_url'`; если `enabled?` и `remote.awaiting_customer` → добавить `'awaiting_customer' => true`.
6. `gateway.rb`: `external_data: QrCode.apply({ 'redirect_url' => remote.url }, remote)`. Если `Operation` с `operation_id == remote.id` уже есть, не создавать вторую: обновить её (`payment_session`, `fingerprint`, `state`, `program`), а прежнюю сессию, если она может перейти в отказ (`can_fail?`), перевести через `fail`. Всё в одной транзакции.
7. `sync.rb`: после чтения договора посчитать `QrCode.apply(@session.external_data, remote)` и сохранить, только если хеш изменился.

## Тесты — написать
1. Договор без новых полей читается как раньше: `qr_url` nil, `awaiting_customer` false. `qrUrl` с `http://` или не строка → nil.
2. `409 reference_in_use`, прежний `open` → отмена, затем создание с ключом `…-again`. Проверить порядок запросов.
3. Прежний `processing` с `awaitingCustomer: true` → отмена и создание. С `false` → `Unavailable`, отмены не было.
4. Прежний `completed` → `Refused`, отмены не было.
5. Отмена вернула 202, 409, 503 или обрыв → `Unavailable`, второго создания нет.
6. Второй `409` подряд → `Unavailable`, запросов создания ровно два.
7. Другой `409` → `Refused`, как раньше.
8. `200` с прежним договором, у которого уже есть `Operation` → запись одна, привязана к новой сессии, прежняя сессия закрыта.
9. `QrCode`: выключен → полей нет; включён → есть; `qrUrl` пропал или договор `completed` → `qr_url` убран; `redirect_url` не тронут.
10. `Sync` добавляет и убирает `qr_url` и не пишет в базу, если ничего не изменилось.
11. Текст ошибок не содержит `qrUrl` и `pageUrl`.

Тесты 2, 3, 5 и 8 должны падать до правки.

## ✅ Делать
- [ ] тесты запускать только по файлам зоны, скриптом из задания агенту

## ❌ Не делать
- [ ] не менять файлы вне зоны, `spree/` и `packages/`: `start_installment.rb` и контроллер сейчас правит другой исполнитель
- [ ] не отменять оформленную или проверяемую покупку — это деньги покупателя
- [ ] не коммитить и не пушить, не обращаться к настоящему шлюзу
- [ ] не рефакторить то, чего нет в шагах

## Стоп-условие
Шаг противоречит коду или нужен файл вне зоны → остановись и сообщи.

## Готово, когда
- тесты зоны → `0 failures`; `git status --porcelain` показывает только файлы зоны

## Отчёт
Чеклист всех пунктов с доказательствами, изменённые файлы, отклонения, что не сделано. Сжато.
