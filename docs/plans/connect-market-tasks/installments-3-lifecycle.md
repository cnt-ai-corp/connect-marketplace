# ТЗ installments-3: резерв, сверка, отправка, отмена
Статус: принято, проверка полного пути в `installments-3b-end-to-end.md`
Исполнитель: haiku
Сначала прочитать `installments-0-contract.md`.

## Зона ответственности (пути от `deploy/connect-market/server/`)
- `app/models/connect_market/installments/{hold,unwind,handover,guard_placement,guard_cancel,guard_refund,guard_dispatch}.rb`;
- `app/jobs/connect_market/installments/{reconcile_job,handover_job}.rb`, `app/subscribers/connect_market/installments/dispatch_subscriber.rb`;
- `config/initializers/connect_market_installments_lifecycle.rb`, `config/recurring.yml` (одна запись), `config/locales/connect_market_installments.{ru,en}.yml`;
- `spec/models/connect_market/installments/lifecycle/**`.

## Шаги
1. `Hold.extend(session)`: резервам владельца (`Spree::StockReservation.for_order(owner)`) поставить `expires_at = max(текущее, session.expires_at + 15 минут, сейчас + 15 минут)`. Резервов нет: `Spree::StockReservations::Reserve.call(cart: owner)`, затем то же. Не удалось зарезервировать → вернуть false. Общую настройку магазина не менять.
2. `GuardPlacement` на `carts.complete.validate` и `orders.complete.validate`: у владельца есть `Session` в `processing` или `completed` либо платёж рассрочки → отпечаток должен совпасть с `operation.fingerprint`. Для черновика заказа ещё проверить остаток каждой строки с учётом собственного резерва (`Spree::Stock::Quantifier`, образец `spree/core/app/models/spree/stock/availability_validator.rb`). Не прошло → `errors.add` и `reject!`, как в `seller_sites/block_transfer.rb`. Заказы без рассрочки не затрагивать.
3. `Unwind.call(session, reason:)`: записать `cancel_requested_at` и `attention`, вызвать `client.cancel` с постоянным ключом `"#{session.prefixed_id}-unwind"`. `:canceled` → `Sync.call(session)`. `:pending` → ждать сверки. `:refused` → `attention: 'cancel_refused'`, `Rails.error.report`.
4. `DispatchSubscriber` на `fulfillment.fulfilled` (образец `spree/core/app/subscribers/spree/seller_transfer_subscriber.rb`): если у заказа есть платёж рассрочки, поставить `HandoverJob`. `Handover.call(order)`: `handed_over_at ||= now`; `client.fulfill` с ключом `"#{session.prefixed_id}-handover"`; `:accepted` → `handover_confirmed_at` и `Spree.payment_capture_workflow.call(payment:)` на всю сумму; `:refused` → `attention: 'handover_refused'`. Вторая посылка ничего не отправляет. Недоступность рассрочки после отправки отгрузку не отменяет, отметку повторит сверка.
   До отправки: `GuardDispatch` на `fulfillments.fulfill.validate`. У заказа рассрочка и выдача ещё не отмечена → `client.fetch`; состояние не `completed` → `reject!` «Рассрочка отменяется или ещё не оформлена, товар не отправляйте»; `Unavailable` → `reject!` «Не удалось проверить рассрочку, повторите через минуту». Почему: до отметки о выдаче договор могут отменить.
5. `GuardCancel` на `orders.cancel.before_cancel`: у заказа рассрочка → `client.fetch`; операция ещё не отменена и `cancelable == false` → `reject!` с причиной по-русски; `Unavailable` → `reject!` «Рассрочка сейчас недоступна, повторите позже».
6. `GuardRefund` на `refunds.create.validate`: платёж рассрочки и сумма меньше `payment.amount` → отказ «Покупку в рассрочку можно вернуть только целиком». Выдача уже отмечена (`handed_over_at`) → отказ на любую сумму: «Возврат после отправки оформляет магазин». Как прочитать сумму до создания возврата, смотри `spree/core/app/workflows/spree/refunds/create.rb`.
7. `ReconcileJob`, раз в минуту, до 50 операций с наименьшим `last_checked_at`, в работе: состояние не конечное; или `completed` без размещённого заказа; или `cancel_requested_at` без `canceled`; или `handed_over_at` без подтверждения. Для каждой: `Sync`; `blocked_at` старше 20 минут или отпечаток не совпал → `Unwind`; повтор отметки о выдаче; продление резерва для `signed` и `review`. Удалять только неразмещённые черновики, на которые ссылается `SiteRequest`, у которых `cart_id` пуст, а операция уже 24 часа в `declined/expired/canceled`. Черновик, созданный из корзины, не трогать: на него перенесены её платежи и резервы. Операция и `SiteRequest` остаются, статус отдаётся из `Operation.state`. Ошибка одной операции не останавливает остальные. Операция в `signed` дольше суток → `attention: 'processing_too_long'`, резерв держать дальше. Проблема старше часа → `Rails.error.report` один раз. Одновременный запуск двух задач не должен повторять действия: `with_lock` на операции, но без сетевого запроса внутри блокировки корзины или заказа.

## Тесты
1. Резерв живёт после 10 минут; другой покупатель не может забрать товар; после `expired` резерв снят.
2. Товар куплен другим после истечения резерва: заказа нет, договор отменён, платёж `void`, корзина снова доступна.
3. Корзину изменили во время подписи: заказа нет, отмена запрошена.
4. Две посылки → один `fulfill`; платёж списан на всю сумму; `SellerTransfer` нет.
5. Отправка: договор `canceling` или `canceled` → отказ; недоступность → отказ; `completed` → проходит. Отмена заказа: разрешена, отклонена, шлюз недоступен. При отказе заказ остаётся действующим.
6. Возврат: часть отклонена; вся сумма до отметки о выдаче проходит; после отметки отклонена.
7. Вебхук не пришёл: сверка размещает заказ. Черновик сайта удаляется через 24 часа после отказа, статус по токену остаётся; черновик корзины и размещённый заказ не удаляются.
8. Обычные заказы: отмена, возврат, отгрузка, оформление без изменений и без обращений к шлюзу.

## Готово, когда
`ruby -c` → `Syntax OK`; `git status --porcelain` только из зоны.
