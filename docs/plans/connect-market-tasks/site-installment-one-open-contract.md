# ТЗ: одна открытая рассрочка на покупку, отказ шлюза и новые контакты
Статус: принято
Исполнитель: implementer (haiku)

## Цель
У покупателя на сайте продавца не бывает двух открытых договоров на одну покупку. Окончательный отказ шлюза приходит на сайт как отказ, а не как временный сбой, и исправленные покупателем контакты попадают в заказ.

## Контекст
Файл `deploy/connect-market/server/app/models/connect_market/seller_sites/start_installment.rb`.
- `create_session`: любая причина `Installments::Client::Error` превращается в `Unavailable` (503). Но `Client::Refused` — окончательный отказ, повтор не поможет.
- `same_contract`: повтор с тем же ключом возвращает прежний договор. Имя, телефон и адрес из нового запроса теряются: они лежат в `customer_note` черновика, который собирает `order_params`.

## Зона ответственности
Можно менять только `start_installment.rb`, `deploy/connect-market/server/app/controllers/connect_market/store_site_installments_controller.rb` (только метод `create`), `deploy/connect-market/server/config/locales/` (только ключи `connect_market.errors.site_installments.*`) и `deploy/connect-market/server/spec/requests/connect_market/site_installments_spec.rb`.
Нужен другой файл → стоп, сообщить.

## Шаги
1. `create_session`: если `error.cause` — `Installments::Client::Refused`, поднять `Error, message(:unavailable_for_order)`. Для остальных `Installments::Client::Error` остаётся `Unavailable`.
2. Вынести текст заметки из `order_params` в приватный метод `customer_note(details)`. Текст не менять.
3. `same_contract(taken, lines, details)`: после обеих проверок `key_reused`, если `taken.order` есть, не `completed?` и `taken.order.customer_note != customer_note(details)`, вызвать `taken.order.update!(customer_note: customer_note(details))`. Вызов в `call` поправить.

4. Замена прежней покупки. `StartInstallment` принимает `replaces: []`, контроллер передаёт `params[:replaces]`. Проверка: `nil` → `[]`; иначе массив не длиннее 10 из строк по `KEY_FORMAT`, без самого `key`, иначе `Error, message(:key_invalid)`.
5. В `call` после блока `if taken` и после `guard_phone_limit!` для каждого ключа из `replaces` найти `SiteRequest` этого же `seller_site`. Не найден → пропустить. Иначе:
   - нет `operation`: если `created_at > CLAIM_TTL.ago` → вернуть `Outcome.new(state: :pending, request: nil)`; старше → `discard(request, strict: true)`;
   - `operation` есть: сначала `Installments::Sync.call(operation.payment_session)`, при `Client::Unavailable` или `Client::Refused` → `Unavailable, message(:unavailable)`. Затем по `operation.reload.state`:
     `declined`, `expired`, `canceled`, `completed` → пропустить;
     `signed`, `review` → `Error, message(:previous_in_progress)`;
     `canceling` → `Unavailable, message(:unavailable)`;
     `open` → `gateway_for_site.cancel_payment_session(payment_session: operation.payment_session)`. `Spree::Core::GatewayError` → `Unavailable, message(:unavailable)`. После вызова `operation.reload.state` обязан быть `canceled`, иначе `Unavailable`.
   Если у прежней `operation` нет `payment_session` (черновик удалён через сутки) → пропустить. После подтверждённой отмены снять резерв товара прежнего черновика.
   Новый договор открывается, только когда все прежние прошли эту проверку. Запись прежнего `SiteRequest` не удалять: по её токену покупатель видит статус.
6. Текст `previous_in_progress`: ru «Предыдущая рассрочка уже подписана и оформляется. Дождитесь её результата.», en «The previous installment is already signed and being processed. Wait for its result.» Во все языки, где есть соседние ключи `site_installments`.

## Тесты — написать
1. Шлюз отвечает окончательным отказом при создании → 422, черновика и `SiteRequest` не осталось.
2. Шлюз недоступен при создании → 503, как раньше.
3. Повтор с тем же ключом и другим телефоном → 201 и тот же токен, в заметке заказа новый телефон, заказ один.
4. Заказ уже оформлен → заметка не меняется.
5. Повтор с тем же ключом и другим составом → 422, заметка не меняется.

6. `replaces` с открытым договором → прежний отменён в шлюзе, затем создан новый. Порядок запросов к шлюзу проверить: отмена раньше создания.
7. Отмена не подтвердилась (сеть или `canceling`) → 503, новый договор в шлюзе не создавался. Повтор того же запроса после успешной отмены → 201.
8. Прежний `signed` → 422 с новым текстом, новый договор не создан.
9. Прежний `expired`, `declined`, `canceled`, `completed` → новый создаётся без запроса отмены.
10. Прежний ещё создаётся → 202, новый не создан.
11. Ключ другого сайта в `replaces` → пропущен, чужой договор не тронут.
12. `replaces` не массив, не UUID, 11 элементов → 422.
13. Два запроса с одним `key` → один договор (если такой тест уже есть, назови его).

Тесты 1, 3, 6 и 7 должны падать до правки. Состояния сверь с `STATUSES` в контроллере. Образцы заглушек шлюза возьми в этом же файле тестов.

## ✅ Делать
- [ ] запускать `скрипт тестов с корнем worktree и путём spec/requests/connect_market/site_installments_spec.rb` (путь к скрипту дан в задании агенту)

## ❌ Не делать
- [ ] не менять файлы вне зоны, `spree/` и `packages/`
- [ ] не писать телефон и адрес в журнал и в ответ API — это личные данные
- [ ] не коммитить и не пушить
- [ ] не рефакторить то, чего нет в шагах

## Стоп-условие
Шаг противоречит коду или нужен файл вне зоны → остановись и сообщи.

## Готово, когда
- файл тестов → `0 failures`
- `git status --porcelain` показывает только файлы зоны

## Отчёт
Чеклист всех пунктов с доказательствами, изменённые файлы, отклонения, что не сделано. Сжато.
