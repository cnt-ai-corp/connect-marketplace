# ТЗ: первый взнос, часть 1. Сервер
Статус: в работе
Исполнитель: haiku

## Цель
Сервер знает, что подписанный договор ждёт первого взноса: держит товар всё это время, отдаёт сумму и срок сайту и витрине, показывает продавцу список ожидающих.

## Контекст
- Все пути от `deploy/connect-market/server/`. Модуль: `app/models/connect_market/installments/`.
- Покупатель передаёт взнос продавцу сам. Продавец подтверждает получение на странице рассрочки, не у нас. Заказ у нас создаётся только при состоянии `completed`, это уже так (`sync.rb`, `place_order`).
- В ответе рассрочки о заказе появится необязательное поле: `"downPayment": {"amount": 2500000, "state": "awaiting", "expiresAt": "2027-01-10T10:00:00Z", "customerMarkedAt": "2027-01-09T12:00:00Z"}`. `customerMarkedAt` может отсутствовать. `status` в это время `processing`, у нас это состояние `signed`.
- Состояния взноса: `not_requested`, `awaiting`, `not_received`, `received`, `canceled`.
- Подтверждают обе стороны: покупатель отмечает на странице договора, что взнос передан, затем продавец отвечает там же. Порядок решает рассрочка, у нас кнопок подтверждения нет.
- Срок мы сами не закрываем: ожидание кончается, только когда рассрочка пришлёт другой `status`. Срок может пройти, а ожидание остаться.

## Пять ответов (правило 12)
1. Одна операция: подтверждает взнос человек на странице рассрочки. Инструмента MCP нет, потому что про деньги отвечает человек.
2. Ссылка: страница договора, поле `continue_url` / `redirect_url`.
3. Связь: хорошая — опрос и вебхук; слабая — прежнее состояние остаётся; рассрочка не отвечает — резерв держится до срока плюс 2 часа; обе стороны без связи — итог узнаёт сверка.
4. Повтор: чтение повторять безопасно, запись здесь только своя, под прежней блокировкой.
5. QR: новых данных в коде нет.

## Зона ответственности
`app/models/connect_market/installments/{client,http_client,operation,sync,hold}.rb`, новый `app/models/connect_market/installments/down_payment.rb`, `app/jobs/connect_market/installments/reconcile_job.rb`, `app/controllers/connect_market/store_site_installments_controller.rb`, новый `app/controllers/connect_market/seller_down_payments_controller.rb`, `config/routes.rb`, новый `db/migrate/20261223100000_add_down_payment_to_connect_installments.rb`, `spec/support/fake_installments_client.rb`, новые `spec/models/connect_market/installments/down_payment_spec.rb`, `spec/requests/connect_market/seller_down_payments_spec.rb`, а также `spec/models/connect_market/installments/http_client_spec.rb` и `spec/requests/connect_market/site_installments_spec.rb` (только новые примеры). Всё остальное только читать.

## Шаги
1. Миграция `AddDownPaymentToConnectInstallments < ActiveRecord::Migration[8.1]`: в таблицу `connect_installment_operations` колонки `down_payment_minor` (bigint, null), `down_payment_state` (string, null), `down_payment_expires_at` (datetime, null), `down_payment_claimed_at` (datetime, null).
2. `client.rb`: рядом с `Operation` добавь `DownPayment = Data.define(:amount_minor, :state, :expires_at, :claimed_at)` и `DOWN_PAYMENT_STATES = %w[not_requested awaiting not_received received canceled].freeze`. В `Operation` добавь необязательное поле `down_payment` с умолчанием `nil` тем же способом, что `qr_url`. Комментарий над `Operation` дополни словом о взносе.
3. `http_client.rb`, `operation_from`: передай `down_payment: down_payment_from(data['downPayment'])`. Новый приватный метод: не `Hash` → `nil`; `amount_minor` через `whole`; `state` не из списка → `'awaiting'`; `expires_at` и `claimed_at` через `Time.iso8601`, отсутствуют → `nil`. Ошибка разбора внутри блока взноса (`KeyError`, `ArgumentError`, `TypeError`) уже превращается в `Client::Unavailable` методом `operation_from`, свой `rescue` не добавляй.
4. `operation.rb`: метод `waiting_for_down_payment?` → `state == 'signed' && down_payment_state == 'awaiting'`; scope `waiting_for_down_payment` с тем же условием.
5. `down_payment.rb`, модуль `ConnectMarket::Installments::DownPayment`:
   - `self.attributes_for(remote)` → хэш четырёх колонок из `remote.down_payment`; при `nil` все четыре `nil`;
   - `self.apply(external_data, remote)` → копия `external_data.to_h` без ключа `down_payment`; если `remote.state == 'signed'` и `remote.down_payment&.state == 'awaiting'`, добавь `'down_payment' => payload`;
   - `self.payload(amount_minor:, expires_at:, claimed_at:)` → `{ 'amount' => Integer, 'expires_at' => iso8601 или nil, 'claimed_at' => iso8601 или nil }`.
6. `sync.rb`, `call`: в `operation.update!` добавь `**DownPayment.attributes_for(remote)`. Строку с `QrCode.apply` дополни: результат пропусти через `DownPayment.apply(…, remote)`, сравнение и запись `external_data` остаются одним действием. Внутри класса `Sync` имя `DownPayment` должно указывать на модуль `ConnectMarket::Installments::DownPayment`, а не на `Client::DownPayment`.
7. `sync.rb`, ветка `'signed', 'review'`: `Hold.extend(@session, deadline: operation.waiting_for_down_payment? ? operation.down_payment_expires_at : nil, waiting: operation.waiting_for_down_payment?)`.
8. `hold.rb`: `self.extend(session, waiting: false, deadline: nil)`. Константа `WAITING_GRACE = 2.hours` с комментарием, зачем она: рассрочка может не отвечать дольше обычного запаса. При `waiting` нижняя граница `[Time.current, session.expires_at, deadline].compact.max + WAITING_GRACE`, иначе прежняя с `GRACE`. Другие вызовы `Hold.extend` не меняются.
9. `reconcile_job.rb`:
   - `unwind_if_stale`: ветка сравнения `Fingerprint` не выполняется при `operation.waiting_for_down_payment?`, потому что покупатель мог уже отдать деньги продавцу. Ветки `cancel_requested_at` и `blocked_too_long?` прежние.
   - `flag_problems`: для ожидающего взнос срок считается не от `created_at`, а от `down_payment_expires_at` (нет срока → от `created_at`), порог тот же `SIGNED_FOR`.
10. `store_site_installments_controller.rb`:
   - `state_payload`: ключ `down_payment`: для `operation&.waiting_for_down_payment?` — `DownPayment.payload(...)` из колонок операции, иначе `nil`;
   - `continue_url`: пока `waiting_for_down_payment?`, адрес отдаётся и после `session.expired?`; остальные условия прежние.
11. `seller_down_payments_controller.rb`, класс `SellerDownPaymentsController < Spree::Api::V3::Seller::BaseController`, `scoped_resource :seller_profile`, образец `seller_installments_controller.rb`. `index` отдаёт `{ data: [...] }`: операции `Installments::Operation.waiting_for_down_payment.where(seller: current_seller)`, по `down_payment_expires_at` по возрастанию, не больше 100. Строка: `id` (`payment_session.prefixed_id`), `amount` (копейки, целое), `currency` (`payment_session.currency`), `total` (`Spree::Money::Rounding.format(payment_session.amount, payment_session.currency)`), `expires_at`, `claimed_at`, `created_at` (iso8601 или `nil`), `items` (массив `{ name:, quantity: }` из `payment_session.owner.line_items`; нет владельца → `[]`), `url: nil`. Операции без `payment_session` пропусти. Имени, телефона и адреса покупателя в ответе нет. Загрузи связи так, чтобы число запросов не росло со строками.
12. `routes.rb`: рядом с `get 'installments', to: 'seller_installments#show'` добавь `get 'installments/down_payments', to: 'seller_down_payments#index'`.
13. `fake_installments_client.rb`: метод `set` уже принимает `**attributes`; убедись, что `down_payment:` через него проходит. Если проходит, файл не меняй.

## Поправки (важнее шагов)
- Ждут взноса до 10 дней. Ожидание — состояния `awaiting` и `not_received`: ответ «не получен» договор сам не закрывает, его закрывает `status`.
- `state` взноса отдаётся сайту, в `external_data` и в список продавца.
- `downPayment.sellerUrl` хранится в `down_payment_seller_url` и отдаётся только продавцу, полем `url`. Принимается только https.

## Тесты — написать
1. HTTP: `downPayment` со всеми полями разобран; без `customerMarkedAt` → `claimed_at: nil`; поля нет → `down_payment: nil`; дробная сумма → `Client::Unavailable`; незнакомое состояние → `awaiting`.
2. Sync: `signed` и `awaiting` → колонки и `external_data['down_payment']` заполнены, заказ не создан, сессия `processing`.
3. Sync: следующий ответ без взноса или `completed` → ключа `down_payment` в `external_data` нет.
4. Резерв: ожидание со сроком через 72 часа → `expires_at` резерва не раньше срока плюс 2 часа. Обычный `signed` → прежний запас 15 минут.
5. Срок прошёл, рассрочка всё ещё отвечает `awaiting` → сессия не закрыта, резерв продлён.
6. `canceled` после ожидания → резерв снят, сессия `canceled`, корзина снова принимает оплату: `payment_session_settled?` ложно.
7. Сверка: ожидает взнос, отпечаток корзины изменился → отмена не запрошена. Не ожидает → запрошена, как раньше.
8. Сверка: ожидание 48 часов при сроке 72 → `attention` пусто. Срок прошёл больше суток назад → `processing_too_long`.
9. Статус сайта: `down_payment` с суммой и сроком, `continue_url` есть после истечения сессии; при `completed` → `down_payment: null`.
10. Список продавца: только свои операции; чужих нет; без входа 401; в ответе нет имени, телефона и адреса; пустой список → `[]`.

## ✅ Делать
- [ ] `spec.sh <корень твоего worktree> spec/models/connect_market/installments spec/jobs/connect_market/installments spec/requests/connect_market/site_installments_spec.rb spec/requests/connect_market/installments_journey_spec.rb spec/requests/connect_market/seller_installments_spec.rb spec/requests/connect_market/seller_down_payments_spec.rb` → 0 failures
- [ ] старые примеры проходят без изменений — договоры без взноса должны работать как раньше
- [ ] комментарии в коде на английском, только к неочевидному

## ❌ Не делать
- [ ] не менять файлы вне зоны: их правят параллельные исполнители
- [ ] не коммитить, не пушить, не ставить пакеты, не обращаться к рабочим серверам: это решает оркестратор
- [ ] не улучшать и не переписывать то, чего нет в шагах: лишнее не пройдёт приёмку
- [ ] не считать взнос, платёж или срок самому и не брать цену из браузера: суммы приходят только с сервера рассрочки
- [ ] не писать слова «кредит» и «проценты», названия партнёров и настоящие условия: репозиторий открыт, в тестах только вымышленные суммы
- [ ] не запускать `npx biome`: он качает чужую версию

## Стоп-условие
Шаг противоречит коду, нужен файл вне зоны или тест падает не из-за твоей правки: остановись и сообщи.

## Готово, когда
- все команды из «Делать» → exit 0
- `git status --porcelain` показывает только файлы зоны

## Отчёт
Чеклист всех пунктов «Тесты», «Делать», «Не делать» и «Готово, когда» с доказательствами (команда и итоговая строка), изменённые файлы, отклонения, что не сделано. Сжато.
