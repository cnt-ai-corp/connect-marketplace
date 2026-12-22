# ТЗ: окончательный отказ сервера рассрочки
Статус: в работе
Исполнитель: haiku

## Цель
Если сервер рассрочки окончательно отказал показать договор, сотрудники узнают об этом один раз, а фоновые задачи не падают и не повторяют жалобу каждую минуту.

## Контекст
- `Client::Refused` значит окончательный отказ: например, ключи магазина отозваны. `Client::Unavailable` значит «спросить позже».
- `SyncJob` не ловит `Refused`: задача остаётся в списке упавших. После пяти `Unavailable` происходит то же, хотя `ReconcileJob` и так спрашивает раз в минуту.
- В `ReconcileJob#reconcile` отказ попадает в `rescue StandardError` и пишется в журнал ошибок каждую минуту.
- `Sync.call` вызывают ещё страницы покупателя, они ловят `Refused` сами. Поэтому `Sync` продолжает его бросать.

## Зона ответственности
Можно менять, пути от `deploy/connect-market/server/`:
- `app/models/connect_market/installments/operation.rb`
- `app/models/connect_market/installments/sync.rb`
- `app/jobs/connect_market/installments/sync_job.rb`
- `app/jobs/connect_market/installments/reconcile_job.rb`
- `app/controllers/connect_market/store_site_installments_controller.rb`, только метод `refresh`
- `spec/requests/connect_market/site_installments_spec.rb`
- `spec/support/fake_installments_client.rb`
- `spec/models/connect_market/installments/sync_spec.rb`
- `spec/models/connect_market/installments/lifecycle/reconcile_spec.rb`
- новый `spec/jobs/connect_market/installments/sync_job_spec.rb`

Всё остальное только читать.

## Шаги
1. `operation.rb`: публичный метод `gateway_refused!(source:)`. Если `attention` пустое: записать `attention: 'gateway_refused'` и один раз вызвать `Rails.error.report(Client::Error.new('Installments gateway refused to show the contract'), handled: true, context: { operation_id: operation_id }, source: source)`. Если `attention` уже заполнено, ничего не делать: сотрудники уже предупреждены, а прежняя причина важнее.
2. `sync.rb`, метод `call`: в `operation.update!` после `client.fetch` сбросить `attention` в `nil`, только если оно равно `'gateway_refused'`. Другие значения не трогать.
3. `sync_job.rb`:
   - `retry_on Client::Unavailable, wait: :polynomially_longer, attempts: 5` получает блок, который ничего не делает, с комментарием: `ReconcileJob asks again every minute, so an outage leaves no failed job.`;
   - `perform` ловит `Client::Refused` и вызывает `session.installment_operation&.gateway_refused!(source: 'connect_market.installments.sync')`.
4. `reconcile_job.rb`, метод `reconcile`: отдельный `rescue Client::Refused` перед `rescue StandardError`: `operation.reload.gateway_refused!(source: 'connect_market.installments.reconcile')`.
5. `fake_installments_client.rb`: метод `refuse_fetch!(refused = true)`. Пока включён, `fetch` записывает вызов в `@calls` и бросает `Refused, 'installments gateway refused (401 unauthorized)'`.
6. `store_site_installments_controller.rb`, метод `refresh`: перед `rescue Client::Error` отдельный `rescue ConnectMarket::Installments::Client::Refused`: `operation.update!(last_checked_at: Time.current)`, затем `operation.gateway_refused!(source: 'connect_market.installments.status')`, вернуть `nil`. Без отметки времени каждый опрос страницы снова обращался бы к серверу рассрочки. Остальные ветки не менять.

## Тесты
1. `SyncJob`, отказ: `perform_now` не бросает, `attention` равно `gateway_refused`, состояние договора и заказ не изменились.
2. `SyncJob`, сервер недоступен все пять раз: после последней попытки исключения наружу нет.
3. `ReconcileJob`, отказ три запуска подряд: `Rails.error.report` вызван один раз.
4. `ReconcileJob`, два договора, первому отказано: второй всё равно обработан.
5. Отказ, затем сервер снова отвечает `completed`: заказ оформлен, `attention` пустое.
6. `attention` было `amount_mismatch`: отказ его не заменяет и ничего не пишет в журнал.
8. Страница статуса, отказ, два запроса подряд: оба отвечают 200 с прежним состоянием, `fetch` вызван один раз, ошибка записана один раз.
7. `Sync.call` при отказе по-прежнему бросает `Client::Refused`.

## Делать
- [ ] Комментарии по-английски и только там, где неочевидно.
- [ ] Все прежние проверки в `spec/models/connect_market/installments` и `spec/requests/connect_market/*installments*` проходят.

## Не делать
- [ ] Не менять `Unwind`, `Handover`, `Gateway` и другие контроллеры: у них своя обработка отказа.
- [ ] Не писать в журнал ключи, адреса и данные покупателя.
- [ ] Не коммитить и не пушить.

## Стоп-условие
Нужен файл вне зоны, шаг невыполним или падает чужой тест: остановись и сообщи.

## Готово, когда
- Проверки из «Тесты» и все прежние проходят, `0 failures`.
- `git status --porcelain` показывает только файлы зоны.

## Отчёт
Чеклист по шагам и тестам с доказательством: команда и итоговая строка. Отклонения. Что не сделано.
