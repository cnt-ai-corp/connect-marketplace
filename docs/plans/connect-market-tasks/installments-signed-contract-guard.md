# ТЗ: подписанный договор не теряется из-за второго способа оплаты
Статус: в работе
Исполнитель: implementer (haiku)

## Цель
Пока договор рассрочки подписан, этот же заказ нельзя оформить другим способом, а договор с уже переданным взносом не отменяется сам.

## Контекст
Все пути от `deploy/connect-market/server/`.
- `app/models/connect_market/installments/guard_placement.rb` проверяет заказ перед оформлением. Подписанный договор с тем же составом он сейчас пропускает, поэтому заказ можно оформить с оплатой при получении.
- `app/models/connect_market/installments/sync.rb`: ветка `'signed', 'review'` не замечает, что заказ уже оформлен другим способом. Это видно только в `place_order`, то есть после передачи взноса.
- Там же `cancel_session` отменяет оформленный заказ, даже если он оплачен не рассрочкой.
- `app/models/connect_market/seller_sites/start_installment.rb`: `paid_replaced` возвращает прежний договор только в состоянии `completed`, а `cancel_replaced!` может отменить подписанный договор, по которому ждём взнос.
- `Operation#down_payment_in_progress?` и `Operation#waiting_for_down_payment?` уже есть, менять `operation.rb` не нужно.

## Пять пунктов правила 12
- Одно действие: проверка стоит в общем процессе оформления, её проходят экран, API и MCP. Нового действия нет, поэтому нет и нового инструмента MCP.
- Ссылка и QR: не меняются. Повторное начало покупки возвращает прежний договор и его ссылку.
- Связь: сервер рассрочки недоступен → состояние не меняется, следующая сверка повторит шаг.
- Повтор безопасен: отмена идёт через `Unwind` с постоянным ключом.
- Секретов и личных данных нет.

## Зона ответственности
Можно менять только:
- `app/models/connect_market/installments/guard_placement.rb`
- `app/models/connect_market/installments/sync.rb`
- `app/models/connect_market/seller_sites/start_installment.rb`
- `config/locales/connect_market_installments.ru.yml`
- `config/locales/connect_market_installments.en.yml`
- `spec/models/connect_market/installments/lifecycle/guards_spec.rb`
- `spec/models/connect_market/installments/lifecycle/unwind_spec.rb`
- `spec/models/connect_market/installments/down_payment_spec.rb`
- `spec/requests/connect_market/site_installments_spec.rb`

Всё остальное только читать. Нужен файл вне списка → стоп, сообщить.

## Шаги
1. `guard_placement.rb`, метод `call`: сразу после блока `if operation.cancel_requested_at ... end` и до проверки `Fingerprint` добавь строку
   `return workflow.reject!(I18n.t('connect_market.installments.errors.contract_signed')) if signed_and_unpaid?(operation)`
   и private-метод:
   ```ruby
   # The buyer signed, and may already have handed the first payment over. Only
   # the contract itself may place this order, and then its payment exists.
   def signed_and_unpaid?(operation)
     operation.state.in?(%w[signed review]) && operation.payment_session&.own_payment.nil?
   end
   ```
2. Локали, раздел `connect_market.installments.errors`, сразу после ключа `changed`:
   - ru: `contract_signed: 'Договор рассрочки уже подписан. Завершите покупку по нему или откажитесь от неё на странице договора.'`
   - en: `contract_signed: 'The installment contract is already signed. Finish the purchase with it, or refuse it on the contract page.'`
3. `sync.rb`, ветка `when 'signed', 'review'`: строку `@session.process if @session.can_process?` оставь. Вызов `Hold.extend(...)` выполняй только когда `placed_another_way?` ложно, иначе вызови `close_unneeded(operation)`. Не используй `return` внутри `case`: после него должен выполниться `settle_requests`.
4. `sync.rb`, private-методы:
   ```ruby
   # The buyer placed the order with another method, so this contract is not needed.
   def placed_another_way?
     owner = @session.owner
     owner.is_a?(Spree::Order) && owner.completed? && @session.own_payment.nil?
   end

   # A contract is not canceled once the buyer says the first payment was handed
   # over: the money is with the seller, so staff settle it with both sides.
   def close_unneeded(operation)
     return Unwind.call(@session, reason: :paid_otherwise) unless down_payment_handed_over?(operation)

     operation.update!(attention: 'paid_otherwise') if operation.attention.nil?
   end

   def down_payment_handed_over?(operation)
     return true if operation.down_payment_state == 'received'

     operation.down_payment_state == 'awaiting' && operation.down_payment_claimed_at.present?
   end
   ```
5. `sync.rb`, `place_order`: блок `if placed && @session.own_payment.nil? ... end` замени на `return close_unneeded(operation) if placed_another_way?`. Строку `return if placed && @session.own_payment.present?` оставь, `placed` и `owner` для неё оставь.
6. `sync.rb`, `cancel_session`: перед `order = @session.owner` добавь
   ```ruby
   # An order paid another way does not depend on this contract, so it stays.
   return unless Spree::Payment.exists?(payment_method_id: @session.payment_method_id, response_code: @session.external_id)
   ```
7. `start_installment.rb`, `paid_replaced`: последнюю строку цикла замени на
   `return earlier if operation.reload.state == 'completed' || operation.down_payment_in_progress?`
   и допиши в комментарий метода предложение: `A signed contract with a first payment in progress comes back too: the money may already be with the seller.`
8. `start_installment.rb`, `cancel_replaced!`: сразу после `state = operation.reload.state` добавь
   `raise Error, message(:previous_in_progress) if operation.down_payment_in_progress?`

## Тесты — написать
`guards_spec.rb`, `describe 'placing an order'`:
1. Договор `signed`, сессия `processing`, платежа рассрочки нет, у заказа платёж `create(:check_payment_method, store:)` на `order.total` → `Spree.order_complete_workflow` отказывает, заказ не оформлен, текст ошибки равен `contract_signed`.
2. То же, состояние `review` → отказ.
3. То же, договор и сессия `canceled` → заказ оформляется с оплатой при получении.

`unwind_spec.rb` или `down_payment_spec.rb`, без заглушки `Unwind` (`and_call_original`):
4. Заказ оформлен другим способом, затем договор становится `signed` → у клиента рассрочки есть вызов `:cancel`, состояние операции `canceled`, заказ по-прежнему `completed?` и не `canceled?`.
5. То же со взносом `awaiting` и `claimed_at` → вызова `:cancel` нет, `attention` равно `'paid_otherwise'`, заказ не отменён.
6. То же со взносом `not_received` → вызов `:cancel` есть.
7. Договор `completed` со взносом `received`, заказ оформлен другим способом → вызова `:cancel` нет, `attention` равно `'paid_otherwise'`.
8. Обычный путь: `signed` со взносом, затем `completed` → заказ оформлен, один платёж рассрочки.
9. Заказ оплачен рассрочкой, затем договор `canceled` → заказ отменён, как и раньше.

`site_installments_spec.rb`:
10. Прежний договор той же корзины ждёт взнос с `awaiting_customer: true`, новый ключ с `replaces` → ответ 201, `token` прежнего договора, вызова `:cancel` нет, новых `:create` нет.
11. То же, но корзина другая → 422 с текстом `previous_in_progress`, вызова `:cancel` нет.

## ✅ Делать
- [ ] Комментарии в коде на английском, коротко — таково правило проекта.
- [ ] Сначала напиши тесты 1, 4 и 10 и покажи, что без правок они падают — иначе не видно, что дыра закрыта.
- [ ] Запускай тесты по одному запуску за раз — у рабочей копии одна база.

## ❌ Не делать
- [ ] Не менять файлы вне зоны — рядом работает другой исполнитель.
- [ ] Не коммитить и не пушить, не добавлять `Gemfile.lock` в правки (если изменился, верни `git checkout -- Gemfile.lock`) — это решает оркестратор.
- [ ] Не менять ожидания существующих тестов. Упал существующий тест → стоп, сообщить.
- [ ] Не использовать в текстах слова «кредит», «проценты», Spree и имена партнёров.
- [ ] Не менять `spree/` и `packages/` — это код upstream.

## Стоп-условие
Шаг невыполним, файл вне зоны, ТЗ противоречит коду или тест падает не по твоей правке — остановись и сообщи.

## Готово, когда
- Четыре изменённых файла тестов и `spec/models/connect_market/installments/sync_spec.rb`, `spec/models/connect_market/installments/gateway_spec.rb`, `spec/models/connect_market/installments/lifecycle/reconcile_spec.rb` → `0 failures`.
- `git status --porcelain` показывает только файлы зоны.

## Отчёт
Чеклист по разделам «Делать», «Не делать» и «Готово, когда» с доказательством у каждого пункта, изменённые файлы, отклонения, что не сделано. Для прошедших проверок только команда и итоговая строка.
