# ТЗ: нельзя отключить магазин, пока возврат запрошен
Статус: в работе
Исполнитель: implementer (haiku)

## Цель
Пока итог запрошенного возврата неизвестен, ключ магазина не стирается.

## Контекст
`Connection#unfinished_operations?` (`deploy/connect-market/server/app/models/connect_market/installments/connection.rb`) смотрит только на состояние покупки. Сразу после запроса возврата и после обрыва связи запись возврата имеет статус `requested`, а покупка ещё `completed` и выдана. `ConnectShop.disconnect` считает её законченной и стирает ключ, после чего итог возврата прочитать нельзя.
Связь возврата с покупкой: `spree_payments.response_code = connect_installment_operations.operation_id`, образец — последнее условие `DUE_SQL` в `reconcile_job.rb`.

## Пять правил QR и слабой связи
- Одно действие: прежнее отключение магазина. Новых адресов нет. Ссылка и QR не нужны.
- Связь: при обрыве во время возврата ключ сохраняется до известного итога. Это проверяет тест 1.
- Повтор: отключение можно нажать снова, когда возврат завершится. Секретов нет.

## Зона ответственности
- `deploy/connect-market/server/app/models/connect_market/installments/connection.rb`
- `deploy/connect-market/server/spec/models/connect_market/installments/lifecycle/goods_return_spec.rb`

## Шаги
1. В `unfinished_operations?` добавь третий `.or(...)`: покупки, у которых `operation_id` входит в `response_code` платежей с возвратом в статусе `requested` и непустым `transaction_id`. Подзапрос строй через `Spree::Refund.joins(:payment)`, данные в Ruby не загружай.
2. Комментарий над методом дополни: a return whose outcome is not known yet.

## Тесты — написать в `goods_return_spec.rb`
1. Действующее подключение у покупки и у счёта магазина, выдача подтверждена, возврат запрошен, покупка ещё `completed` → `ConnectShop.disconnect(seller:, platform:)` возвращает `:unfinished`, `platform` не получил `revoke_connection`, ключ на месте. Затем рассрочка отвечает `returned`, выполнен `ReconcileJob` → то же отключение возвращает `:disconnected`. `platform` — `instance_double(ConnectMarket::Installments::HttpClient, revoke_connection: nil)`. Создание подключения — по образцу `disconnect_shop!` в `guards_spec.rb`.
2. Тот же случай, но запрос возврата закончился `Client::Unavailable` → `:unfinished`.
3. Выдача подтверждена, платёж в статусе `pending` (не списан), рассрочка отвечает `returned`, выполнен `Sync.call(session.reload)` → платёж аннулирован (`void`), записей возврата нет, клиент не получил `cancel` и `return_goods`.

## ❌ Не делать
- [ ] не менять `connect_shop.rb`, `sync.rb`, `gateway.rb`: если тест 3 не проходит без их правки, остановись и сообщи точную ошибку
- [ ] не менять файлы вне зоны, не коммитить, не пушить

## Готово, когда
- тесты 1 и 2 падают без правки `connection.rb` (проверь, временно убрав правку) и проходят с ней
- `spec/models/connect_market/installments` → `0 failures`
- `git status --porcelain` показывает только два файла зоны

## Отчёт
Чеклист всех пунктов с доказательствами, diff `connection.rb`, вывод падения без правки, итоговые строки прогонов, отклонения.
