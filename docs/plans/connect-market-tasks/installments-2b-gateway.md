# ТЗ installments-2b: способ оплаты «Рассрочка», вебхук и перенос состояния
Статус: ждёт installments-1 и 2a
Исполнитель: haiku
Сначала прочитать `installments-0-contract.md`.

## Зона ответственности (пути от `deploy/connect-market/server/`)
- `app/models/connect_market/installments/{session,gateway,sync}.rb`, `app/jobs/connect_market/installments/sync_job.rb`, `config/initializers/connect_market_installments.rb`;
- `config/locales/connect_market_installments.{ru,en}.yml` (новые файлы), `lib/tasks/connect_market_installments_method.rake`;
- `spec/models/connect_market/installments/{gateway,sync}_spec.rb`, `spec/requests/connect_market/installments_webhook_spec.rb`.
`Hold` и `Unwind` пишет ТЗ 3: вызывать по контракту, в спеках подменять через `stub_const` или `allow`.

## Шаги
1. `Session < Spree::PaymentSession` (образец `spree/providers/paypal/app/models/spree/payment_sessions/paypal_checkout.rb`): `has_one :installment_operation`. Имя типа стабильно: `ConnectMarket::Installments::Session`.
2. `Gateway < Spree::Gateway`: `self.api_type` → `'installments'`; `default_name` «Рассрочка»; `session_required?` true; `source_required?` и `payment_profiles_supported?` false; `payment_session_class` → `Session`; `payment_source_class` → nil, если ядро это допускает (проверь вызовы); `paid_to_seller?` true; `available_for_order?(purchase)` → `super && Availability.call(purchase).ok?`.
   - `create_payment_session(order:, amount: nil, external_data: {})`: параметр `amount` не использовать, сумма всегда `order.total`. Не доступно → `Spree::Core::GatewayError` с текстом. Есть открытые сессии этого способа (`pending`, `processing`) у того же владельца: если отпечаток совпал и срок не вышел, вернуть её же; иначе сначала `client.cancel`, и только при `:canceled` перевести в `canceled` и создать новую; `:pending`, `:refused`, `Unavailable` → `GatewayError` «Предыдущая рассрочка ещё оформляется», новой не создавать.
   - Срок 30 минут. Порядок: проверить доступность; закрыть старую операцию; собрать запрос; сохранить сессию `pending` с временным `external_id` вида `new-<uuid>`; `Hold.extend(session)`, false → сессию закрыть и `GatewayError` «Товар закончился»; `client.create` с ключом `"#{session.prefixed_id}-create"`; записать `external_id`, `Operation`, `external_data: { redirect_url }`. Ошибка `create` → сессию в `failed`, поднять `GatewayError`. Адрес покупателю не выдан, поэтому подписать такую операцию он не может, она истечёт сама.
   - Адрес возврата по разделу контракта; из `external_data` ничего не брать.
   - `update_payment_session`: сумма или отпечаток изменились → поднять `GatewayError` (витрина тогда создаст новую сессию); иначе ничего.
   - `complete_payment_session(payment_session:, params: {})` → `Sync.call(payment_session)`. Вернуть сессию; незавершённая операция это не ошибка.
   - `cancel_payment_session`: `:canceled` → `payment_session.cancel`; `:refused` → `GatewayError`; `:pending` и `Unavailable` → `GatewayError` «Рассрочка сейчас недоступна, повторите позже».
   - `void(response_code, options = {})`, `credit(money, response_code, options = {})`, `cancel(response_code, payment = nil, refund: true)`: `client.cancel`. `:canceled` → успешный `Spree::PaymentResponse`; `:refused` → `GatewayError` с понятным текстом; `:pending` → успешный ответ с `requested: true`, исход по разделу «Отложенная отмена». `Client::Unavailable` → `GatewayError`: workflow ядра ловят только её, иначе будет ошибка 500. `credit` на сумму меньше платежа → `GatewayError` «Покупку в рассрочку можно вернуть только целиком». `cancel` с `refund: false` для списанного платежа ничего не отменяет. Проверь сигнатуры по `spree_paypal_checkout/gateway.rb`.
   - `capture(...)` → успешный ответ без обращения к шлюзу: выдачу отмечает `Handover`.
   - `self.accepts_money_amounts = true`, как в `Check`. `can_capture?(payment)` → true только при `operation.handover_confirmed_at`: иначе сотрудник спишет платёж без отметки о выдаче.
   - `parse_webhook_event(raw_body, headers)`: `client.verify_event`; `SignatureError` → `Spree::PaymentMethod::WebhookSignatureError`; возраст проверяет сам `verify_event` по времени подписи доставки, здесь `occurred_at` не проверять, иначе поздний повтор всегда получит 401; найти операцию по `operation_id` и этому способу оплаты; поставить `SyncJob`; вернуть nil. Сети здесь нет, поэтому контроллер отвечает 200, а задача читает состояние сама.
3. `Sync.call(session)`: `fetch`; записать `state`, `last_checked_at`. Сумма или валюта отличаются от сессии → `attention: 'amount_mismatch'`, `Rails.error.report`, заказ не размещать. Дальше по состоянию:
   - `open` → ничего; `signed`, `review` → `session.process`, `Hold.extend`;
   - `completed` → если владелец уже размещён и среди его `payments.valid` нет платежа этой сессии (оплачен другим способом) → `Unwind.call(session, reason: :paid_otherwise)`; если платёж уже есть и заказ размещён, выйти; иначе `Spree.payments_handle_webhook_workflow.call(payment_method:, action: :authorized, payment_session: session, metadata: {})`. Ошибка размещения → `blocked_at ||= Time.current`, `Hold.extend`, исключение не поднимать;
   - `canceling` → ничего, кроме записи состояния; до и после чтения сравнить состояния и передать исход по разделу «Отложенная отмена»;
   - `declined` → `fail`; `expired` → `expire`; `canceled` → `cancel`; если платёж уже был записан, а операция отменена: незавершённый платёж `void!`, списанный оформить возвратом без повторного обращения к шлюзу, размещённый заказ отменить через `Spree.order_cancel_workflow`, если он ещё не отменён и не отправлен; отправленный → `attention: 'canceled_after_dispatch'`.
   При `declined`, `expired`, `canceled` неразмещённому владельцу сразу снять резерв: `Spree::StockReservations::Release.call(owner:)`.
   У операции нет сессии (черновик удалён) → `Sync` не вызывается.
   `Client::Unavailable` пропустить наружу: `SyncJob` повторяет её `retry_on ... attempts: 5`.
   Повторный и одновременный вызов безопасен: переходы сессии и workflow ядра уже идемпотентны, проверь это тестом.
4. Инициализатор: регистрация `Gateway` (как в ТЗ 1), `Client.adapter` не задавать.
5. Rake `connect_market:installments:method`: создаёт один способ «Рассрочка» с `active: false`, `storefront_visible: true`, `capture_method: 'manual'`. Повтор ничего не создаёт.

## Тесты
1. Способ не виден: клиента нет, кабинет выключен, два продавца, категория без кода, валюта не RUB, баланс магазина. Виден, когда всё в порядке.
2. Создание: сумма из базы при подменённом `amount`; присланный `return_url` не попадает в запрос; второй вызов без изменений даёт ту же операцию; после изменения корзины старая отменена и создана новая; отказ в отмене → новой нет.
3. Замена товара на другой той же цены меняет отпечаток.
4. Вебхук: неверная подпись 401; верное 200 и задача в очереди; чужая операция 200 без задачи.
5. `Sync`: каждое состояние; двойной `completed` → один платёж и один заказ; `authorized`, не `paid`; другая сумма → заказа нет.
6. `credit` на часть суммы отклонён; `void` при `:refused` поднимает ошибку.
7. Человек без почты (синтетический адрес) проходит весь путь.

8. Отложенная отмена: `requested` → `void` после `canceled`; возвращается в прежнее состояние после `completed`. То же для возврата.
9. `Unavailable` в `create`, `void`, `credit`: понятная ошибка, не 500; платёж не изменён.
10. Заказ уже оплачен другим способом: второго платежа нет, вызван `Unwind`.

## Готово, когда
`ruby -c` каждого файла → `Syntax OK`; `ruby -ryaml` локалей; `git status --porcelain` только из зоны.
