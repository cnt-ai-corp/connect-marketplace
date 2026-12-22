# ТЗ: возврат товара по рассрочке после выдачи
Статус: в работе
Исполнитель: implementer (haiku)

## Цель
Сотрудник обычным возвратом оплаты возвращает покупку в рассрочку и после выдачи товара. Итог приходит с сервера рассрочки.

## Контекст
Папка `deploy/connect-market/server`, дальше пути от неё. `I` = `app/models/connect_market/installments`.
- Сейчас `I/guard_refund.rb` запрещает возврат после выдачи, а `I/gateway.rb` (`credit`) умеет только отменять договор.
- Новый запрос сервера рассрочки: `POST /v1/merchant/orders/{id}/return`, тело `{}`, нужен `Idempotency-Key`. Ответы: `202` и `status: returning`; `200` и `status: returned`; `409 operation_busy` (повторить через минуту с тем же ключом); `409 payout_in_progress` (магазин сначала подтверждает переданные деньги); `409 invalid_state`; `422 program_not_available` и `422 not_available` (через API не вернуть). Повтор с тем же ключом снова отдаёт `202`, поэтому итог берём только из чтения договора.
- Новые состояния договора: `returning` и `returned`. Сейчас оба становятся `review`, и сайт бесконечно показывает «проверяется».
- Возврат в ядре: `spree/core/app/workflows/spree/refunds/create.rb`. Ошибка `GatewayError` удаляет запись возврата. Ответ с `requested: true` оставляет её в `requested` с `transaction_id`. Незавершённый возврат уже вычтен из `credit_allowed`.

## Пять правил QR и слабой связи
- Одно действие: тот же возврат оплаты, что в панели и Admin API, новых адресов нет. Инструмента MCP для возвратов в продукте нет ни для одного способа оплаты, отдельно для рассрочки не заводим.
- Ссылка и QR: не нужны, действует сотрудник в панели.
- Связь: ответ пришёл → ждём итог; ответа нет → возврат `requested`, итог узнаёт `ReconcileJob`; сервер рассрочки недоступен → запись ждёт.
- Повтор: один ключ на договор, `"<operation_id>-return"`.
- Секретов в текстах и отчётах нет.

## Зона ответственности
- `I/client.rb`, `I/http_client.rb`, `I/gateway.rb`, `I/guard_refund.rb`, `I/sync.rb`, `I/connection.rb`
- `app/jobs/connect_market/installments/reconcile_job.rb`
- `app/controllers/connect_market/store_site_installments_controller.rb`
- `config/locales/connect_market_installments.{ru,en}.yml`
- `spec/support/fake_installments_client.rb` и файлы `spec/**/*installment*`, `spec/**/installments/**`

## Шаги
1. `client.rb`: в `STATES` добавь `returning returned`. Новый метод `return_goods(operation_id, idempotency_key:)` с `NotImplementedError`. Комментарий: возвращает `:returned`, `:returning`, `:busy`, `:payout_in_progress` или `:refused`.
2. `http_client.rb`: в `STATE_MAP` добавь `'returning' => 'returning', 'returned' => 'returned'`. Метод `return_goods` по образцу `cancel`:
   - `200` и `status == 'returned'` → `:returned`; любой другой 2xx → `:returning`;
   - `409`: `operation_busy` → `:busy`, `payout_in_progress` → `:payout_in_progress`, `invalid_state` → `:refused`;
   - `422` с `program_not_available` или `not_available` → `:refused`;
   - остальное → `raise refusal(status, data)`.
   Проверка `409` идёт раньше `refusal`: `operation_busy` может прийти с `retryable: true`.
3. `http_client.rb`, `replace_order`: для `prior.state` из `completed returning returned` → тот же `Refused`, что сейчас для `completed`. Номер занят и после возврата, ждать нечего.
4. `gateway.rb`, `credit`, после проверки суммы:
   - `state` равно `canceled` или `returned` → `success(refund_key)` без запроса;
   - `handover_confirmed_at` есть → новый приватный `return_goods(operation, refund_key)`;
   - `handed_over_at` есть, а `handover_confirmed_at` нет → `GatewayError` с `message('return_not_ready')`;
   - иначе → отмена, как сейчас.
   `return_goods`: `client!.return_goods(operation.operation_id, idempotency_key: "#{operation.operation_id}-return")`. `:returned` и `:returning` → `success(refund_key, requested: true)`: итог запишет `Sync`. `:busy` → `message('return_busy')`, `:payout_in_progress` → `message('return_payout')`, `:refused` → `message('return_refused')`. `Client::Unavailable` → `success(refund_key, requested: true)`: запрос мог дойти. `Client::Refused` → `message('return_refused')`.
5. `guard_refund.rb`: пропускай `canceled` и `returned`. Запрет после выдачи убери: для `handed_over_at` без `handover_confirmed_at` отказывай с `return_not_ready`. Запрет частичного возврата оставь для всех случаев.
6. `sync.rb`:
   - `settle_requests`: `'returned' => 'succeeded'`;
   - новая ветка `when 'returned' then finish_return(requests)`. Если `requests[:refund]` есть, ничего не делает. Иначе берёт `@session.own_payment`: `completed` и `credit_allowed` больше нуля → `Spree.refund_create_workflow.call(payment: payment, refunder: nil)`; `checkout` или `pending` → `payment.void!`. Заказ не отменять: товар уже был выдан;
   - для `returning` ничего не делать.
7. `connection.rb`: в `FINAL_STATES` добавь `returned`. `returning` не добавляй: ключ ещё нужен.
8. `reconcile_job.rb`, `DUE_SQL`:
   - `returned` добавь в первый список `NOT IN`;
   - в двух условиях `<> 'canceled'` замени на `NOT IN ('canceled', 'returned')`;
   - новое условие: есть возврат в `requested` с непустым `transaction_id` по оплате с `response_code = operation_id`. Без него возврат зависнет: после `202` у нас ещё `completed`.
   `SETTLED_STATES` не менять: по нему удаляются черновики.
   В `unwind_if_stale` проверку `operation.state != 'canceled'` не менять.
9. Контроллер: в `STATUSES` добавь `'returning' => 'completed', 'returned' => 'completed'`. В `state_payload` новое поле `returned: operation&.state == 'returned'`. В `start_payload` новое поле `qr_url: qr_url(installment.operation)`.
10. Тексты (ru), en — перевод:
    - `return_not_ready`: «Отправка товара ещё не подтверждена. Повторите через несколько минут.»
    - `return_busy`: «По этой покупке идёт другая операция. Повторите через минуту.»
    - `return_payout`: «Сначала подтвердите или оспорьте полученные деньги в кабинете рассрочки.»
    - `return_refused`: «Эту покупку нельзя вернуть здесь. Обратитесь в поддержку рассрочки.»
    `refund_after_dispatch` удали, если `grep` не находит других мест.
11. Поддельный клиент: `attr_accessor :return_result` (по умолчанию `:returning`) и метод `return_goods` по образцу `fulfill`.

## Тесты — написать
1. `http_client`: каждый ответ из «Контекста» → свой результат; путь, ключ и тело запроса; 500 → `Unavailable`. Состояния `returning` и `returned` читаются. `reference_in_use` с `returned` → `Refused`.
2. Возврат после подтверждённой выдачи → один вызов `return_goods` с ключом `<id>-return`, `cancel` не вызван, запись `requested`.
3. Итог без вебхука: `ReconcileJob` берёт такой договор; `returned` → возврат `completed`; `returning` → остаётся `requested`.
4. Нет ответа → возврат `requested`. Затем три случая: `returned` → `completed`, `returning` → ждёт, `completed` → `failed`, и повторный возврат уходит с тем же ключом.
5. `:busy`, `:payout_in_progress`, `:refused` → ошибка со своим текстом, записи возврата нет.
6. Возврат начат не у нас: `returned` без записи → создан один возврат, `return_goods` не вызван; второй `Sync` второго не создаёт.
7. Второй возврат, пока первый ждёт → отказ, второго вызова нет.
8. Выдача не подтверждена → отказ `return_not_ready`. Возврат части суммы → отказ. До выдачи → отмена, как раньше.
9. Статус сайта: `returned` → `status: completed`, `returned: true`, номер заказа на месте. `start` отдаёт `qr_url` при включённом показе и `null` при выключенном.
10. `disconnect`: `returning` не даёт отключить, `returned` не мешает.

## ✅ Делать
- [ ] новые тесты падают без правки: проверь пункты 2, 3 и 6
- [ ] запуск спеков `spec/models/connect_market/installments spec/jobs/connect_market/installments spec/requests/connect_market` командой, которую дал оркестратор

## ❌ Не делать
- [ ] не менять файлы вне зоны: их правят параллельные исполнители
- [ ] не коммитить, не пушить, не ставить пакеты, не обращаться к рабочим серверам
- [ ] не улучшать и не переписывать то, чего нет в шагах
- [ ] не писать адрес QR-кода в журнал, адрес страницы, события и отчёты об ошибках: по нему видно содержимое заказа

## Стоп-условие
Шаг противоречит коду, нужен файл вне зоны или тест падает не из-за твоей правки: остановись и сообщи.

## Готово, когда
- запуск из «Делать» → `0 failures`
- `git status --porcelain` показывает только файлы зоны

## Отчёт
Чеклист всех пунктов «Тесты», «Делать», «Не делать» и «Готово, когда» с доказательствами (команда и итоговая строка), изменённые файлы, отклонения, что не сделано. Сжато.
