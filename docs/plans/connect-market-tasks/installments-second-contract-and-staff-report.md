# ТЗ: второй договор после повторного нажатия и сообщение сотрудникам
Статус: в работе
Исполнитель: implementer (haiku), две независимые части

## Цель
Повторное нажатие «Купить в рассрочку» на сайте продавца никогда не открывает второй договор, а пометка о проблемном договоре один раз приходит сотрудникам.

## Контекст
- Сайт хранит ключ попытки и список прежних ключей: `client_site/app/lib/installment-key.ts`. `settleAttempt` стирает список, как только сервер ответил. Но сервер может вернуть прежний договор и не создать запись для нового ключа (`StartInstallment#paid_replaced`). Следующее нажатие уходит без прежних ключей и открывает второй договор.
- Пометка `attention` сообщается в `ReconcileJob#report_old_problem` только в тот запуск, который пересёк час от создания договора. Пометка, поставленная позже, не сообщается никогда.

## Пять пунктов правила 12
- Действие прежнее, новых экранов и методов нет, MCP не меняется.
- Ссылка: повторное нажатие ведёт на тот же договор.
- Связь: без ответа сайт повторяет тот же запрос, как и раньше.
- Повтор безопасен: в этом и состоит правка.
- Сообщение сотрудникам содержит только номер договора и оплаты, без данных покупателя.

## Часть А. Сайт продавца
Можно менять: `client_site/app/lib/installment-key.ts`, `client_site/app/lib/installment-key.test.ts`, `deploy/connect-market/docs/developers/storefront-sdk.ru.md`.
1. `settleAttempt`: вместо `{ ...attempt, replaces: [], opened: true }` сохраняй `{ ...attempt, opened: true }`. Комментарий над функцией замени на:
   ```ts
   // Called once the marketplace has answered with a contract. The replaced keys stay: the answer may be an earlier
   // contract, which only they lead to. The marketplace skips the keys that are already closed.
   ```
2. Тест `sends an empty list after the attempt is settled` описывает старое поведение. Переименуй его в `keeps the replaced keys after the attempt is settled`, последнее ожидание замени на `toEqual([first.key])`. Другие ожидания не меняй.
3. Новый тест: ключ, взятый через 30 минут для той же корзины, после `settleAttempt` при следующем вызове `currentAttempt` возвращает тот же ключ и `replaces` с первым ключом.
4. В документе, в пункте про `replaces`, после предложения «Неизвестные и уже закрытые `key` пропускаются.» добавь: «Передавайте прежние `key` при каждом запросе, пока покупка не завершена: в ответе может вернуться прежний договор, и найти его можно только по ним.»

Готово, когда: `node_modules/.bin/vitest run app/lib/installment-key.test.ts app/routes`, `node_modules/.bin/tsc --noEmit` → exit 0; `biome check` из корня репозитория на двух файлах → exit 0.

## Часть Б. Сервер
Пути от `deploy/connect-market/server/`. Можно менять: `app/models/connect_market/installments/operation.rb`, `app/models/connect_market/installments/sync.rb`, `app/jobs/connect_market/installments/reconcile_job.rb`, `spec/models/connect_market/installments/lifecycle/unwind_spec.rb`, `spec/models/connect_market/installments/lifecycle/reconcile_spec.rb`, `spec/requests/connect_market/site_installments_spec.rb`.
1. `operation.rb`, сразу после `gateway_refused!`, публичный метод:
   ```ruby
   # Marks a contract that people must settle, and tells staff at once. An
   # earlier problem is kept, as it is the first cause, so this reports once.
   def needs_staff!(reason, source:)
     return unless attention.nil?

     update!(attention: reason)
     Rails.error.report(Client::Error.new("Installment needs attention: #{reason}"),
                        handled: true, context: { operation_id: }, source:)
   end
   ```
2. `sync.rb`, `close_unneeded`: последнюю строку замени на `operation.needs_staff!('paid_otherwise', source: 'connect_market.installments.sync')`.
3. `reconcile_job.rb`, `flag_problems`: условие `&& operation.attention.nil?` убери, вместо `operation.update!(attention: 'processing_too_long')` вызови `operation.needs_staff!('processing_too_long', source: 'connect_market.installments.reconcile')`.
4. `reconcile_job.rb`: константа `REPORTED_AT_ONCE = %w[paid_otherwise processing_too_long].freeze` рядом с `SETTLED_STATES`. В `report_old_problem` после первой строки добавь
   ```ruby
   # Staff heard about these when they were marked; a cancel that hangs is a new problem.
   return if REPORTED_AT_ONCE.include?(operation.attention) && operation.cancel_requested_at.nil?
   ```
5. Тесты:
   - `unwind_spec.rb`: заказ оформлен другим способом, договор создан 2 дня назад, взнос `awaiting` с `claimed_at` → `Rails.error.report` вызван ровно один раз за два вызова `Sync`.
   - `reconcile_spec.rb`: договор `signed`, взнос просрочен больше суток назад, создан 5 дней назад → за два запуска `ReconcileJob` ровно один `Rails.error.report`, `attention` равно `processing_too_long`.
   - `site_installments_spec.rb`: договор первого ключа ждёт взнос; второй ключ с `replaces: [первый]` отправлен дважды → оба раза 201 и тот же `token`, вызовов `:create` всего один, вызовов `:cancel` нет.

Готово, когда: `unwind_spec.rb`, `reconcile_spec.rb`, `down_payment_spec.rb`, `sync_spec.rb`, `guards_spec.rb`, `site_installments_spec.rb` → `0 failures`.

## ✅ Делать
- [ ] Комментарии в коде на английском — правило проекта.
- [ ] Запускать тесты по одному запуску за раз.

## ❌ Не делать
- [ ] Не менять файлы вне своей части — рядом работает другой исполнитель.
- [ ] Не коммитить и не пушить; `Gemfile.lock` вернуть, если изменился — это решает оркестратор.
- [ ] Не менять ожидания существующих тестов, кроме названного в части А.
- [ ] Не писать «кредит», «проценты», Spree и имена партнёров.

## Стоп-условие
Шаг невыполним, файл вне зоны, ТЗ противоречит коду или тест падает не по твоей правке — остановись и сообщи.

## Отчёт
Чеклист по разделам «Делать», «Не делать» и «Готово, когда» своей части с доказательством, изменённые файлы, отклонения, что не сделано.
