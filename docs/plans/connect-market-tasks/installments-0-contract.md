# Рассрочка: общий контракт для всех ТЗ
Читать до своего ТЗ. План: `docs/plans/connect-market-installments.md`. Пути от `deploy/connect-market/server/`. Имена, сигнатуры и статусы ниже менять нельзя: их используют параллельные исполнители.

## Общие правила (почему)
- `spree/` и `packages/` не менять, кроме файлов, прямо названных в ТЗ: это upstream.
- Не коммитить, не пушить, не обращаться к проду и `vps-rspec.sh`: это делает оркестратор. Спеки запускает CI.
- Репозиторий публичный: никаких телефонов, ключей, локальных путей, названия финансового партнёра и внутренних адресов.
- Слово Spree и «open source» не показывать людям. Тексты для людей на простом русском, без слова «кредит».
- Деньги: `BigDecimal` и целые копейки, никогда float.
- Комментарии в коде на английском, только для неочевидного. Образец стиля: `app/models/connect_market/seller_sites/place_order.rb`.
- Не хватает факта: открыть код и проверить. Противоречие с кодом или нужен файл вне зоны: остановиться и сообщить.
- Отчёт: чеклист шагов, тестов и запретов с доказательством, `git status --porcelain`, отклонения, путь worktree.

## Готовность способа оплаты к выплате
```ruby
ConnectMarket::SingleSeller.for(purchase)      # => Spree::Seller или nil. purchase: Cart или Order.
# seller только если Spree::Carts::PartitionBySeller даёт ровно одну часть с seller_id,
# total_applied_store_credit == 0 и gift_card отсутствует.
ConnectMarket::PaidToSeller.order?(order)      # => true, если покупатель платит продавцу мимо маркетплейса:
# есть ConnectMarket::SiteOrder ИЛИ среди order.settlement_payments.valid есть способ оплаты,
# который отвечает true на paid_to_seller? (respond_to? обязателен).
```

## Граница со шлюзом: `ConnectMarket::Installments::Client`
```ruby
class Client
  class Error < StandardError; end
  class Unavailable < Error; end      # сеть, 5xx: исход неизвестен, повторить
  class Refused < Error; end          # окончательный отказ
  class SignatureError < Error; end
  Operation = Data.define(:id, :state, :url, :expires_at, :amount_minor, :currency, :cancelable, :reason)
  Event = Data.define(:id, :operation_id, :occurred_at)
  STATES = %w[open signed completed canceling declined expired canceled review].freeze
  class_attribute :adapter            # nil на проде, пока нет описания шлюза
  def self.current = adapter          # экземпляр или nil
  def create(request, idempotency_key:) ; end   # => Operation
  def fetch(operation_id) ; end                 # => Operation
  def cancel(operation_id, idempotency_key:) ; end   # => :canceled | :pending | :refused
  def fulfill(operation_id, idempotency_key:) ; end  # => :accepted | :pending | :refused
  def verify_event(raw_body, headers) ; end     # => Event, иначе SignatureError
end
```
Все пять методов базового класса поднимают `NotImplementedError`. `request` — Hash: `merchant_id, order_reference, currency, items: [{title, category, quantity, amount_minor}], shipping_minor, discount_minor, amount_minor, return_url, expires_in` (секунды). `amount_minor == сумма items + shipping_minor - discount_minor`.

Тестовый клиент: `spec/support/fake_installments_client.rb`, класс `FakeInstallmentsClient < ConnectMarket::Installments::Client`: хранит операции в памяти, умеет `set(operation_id, state:, **)`, `cancel_result=`, `fulfill_result=`, `calls`, `unavailable!`. Подпись события: заголовок `X-Test-Signature: valid`. В `app/` тестового клиента нет.

## Таблицы
| Таблица | Поля |
| --- | --- |
| `connect_installment_accounts` | `seller_id` уникальный FK `spree_sellers`; `merchant_id` string null, уникальный; `status` string `none/pending/approved/suspended`, default `none`; `enabled` boolean default false |
| `connect_installment_categories` | `category_id` уникальный FK `spree_categories`; `code` string |
| `connect_installment_operations` | `payment_session_id` null, уникальный FK `spree_payment_sessions`, `on_delete: :nullify`; `seller_id`; `operation_id` string уникальный; `fingerprint` string; `state` string default `open`; `last_checked_at`, `cancel_requested_at`, `handed_over_at`, `handover_confirmed_at`, `blocked_at` datetime null; `attention` string null |
| `connect_installment_requests` | `seller_site_id` FK `connect_seller_sites`; `key` string; `token` string уникальный; `order_id` null; `connect_installment_operation_id` null; уникальный `[seller_site_id, key]` |
Модели: `ConnectMarket::Installments::{Account,CategoryCode,Operation,SiteRequest}`, таблица задаётся через `self.table_name`.
Коды категорий, `CategoryCode::CODES`: `electronics appliances furniture home_goods clothing shoes accessories kids sports auto_parts tools building_materials books education repair_services`.

## Сервисы
```ruby
ConnectMarket::Installments::Gateway < Spree::Gateway         # api_type 'installments', имя «Рассрочка», capture_method 'manual'
ConnectMarket::Installments::Availability.call(purchase)      # => Result(ok?, reason, seller, account); reason: :not_configured :several_sellers :seller_off :category :currency :amount
ConnectMarket::Installments::Fingerprint.for(purchase)        # => String
ConnectMarket::Installments::Sync.call(session)               # => session. Единственное место, которое переносит состояние шлюза к нам
ConnectMarket::Installments::SyncJob.perform_later(payment_session_id)
ConnectMarket::Installments::Hold.extend(session)             # продлить резерв товара
ConnectMarket::Installments::Unwind.call(session, reason:)    # => :canceled | :pending | :refused. Отменяет договор, если разместить заказ нельзя
ConnectMarket::Installments::Handover.call(order)             # одна отметка о выдаче
ConnectMarket::Installments::ReconcileJob                     # каждую минуту
```
`Hold`, `Unwind`, `Handover`, `ReconcileJob` пишет ТЗ installments-3; остальное installments-2. До слияния вызывать их по этим именам.

## Адрес возврата
Шлюз принимает только заранее записанные адреса и сравнивает точно, поэтому id корзины и токена в адресе нет. Адрес собирает сервер, присланный клиентом не используется:
- заказ с сайта продавца (есть `SiteRequest` для этого заказа): `https://<domain сайта>/installment/result`;
- корзина маркетплейса: `#{ENV['CONNECT_STOREFRONT_URL']}/api/installments/return`.
Какая это покупка, браузер помнит сам в cookie `HttpOnly`.

## Отложенная отмена
`client.cancel` может ответить `:pending`; тогда `fetch` отдаёт `canceling`. Наш платёж или возврат остаётся `requested`. Исход передаёт `Sync` через `Spree::Payments::HandleModificationWebhook` (`spree/core/app/workflows/spree/payments/handle_modification_webhook.rb`): операция стала `canceled` → `:void_succeeded` (запись — платёж) или `:refund_succeeded` (запись — возврат); операция вернулась в `completed` → `:void_failed` или `:refund_failed`. Нет записи в `requested` → этот шаг пропустить.

## Отпечаток покупки
Строки (вариант, количество, цена), доставка, скидка, итог, валюта, применённый баланс магазина, id подарочной карты.

## Незнакомый статус
Статус операции, которого нет в `STATES`, это «в обработке», а не ошибка: `Sync` обращается с ним как с `review`, сверка читает операцию дальше, заказ не размещается и не отменяется.

## Кому видна рассрочка
`ConnectMarket::Installments::Audience` (ТЗ 2c): режимы `off`, `test`, `live`, по умолчанию `off`. `Availability` учитывает его сама, причина `:closed`. В спеках, где рассрочка должна работать, `before` ставит `Audience.mode = 'live'`, `after` возвращает прежнее значение.
С сайта продавца тестовый покупатель приходит с заголовком `X-Connect-Installments-Preview`; сервер проверяет его через `Audience.preview_code?`.
В запросе к рассрочке нет имени, телефона и адреса; `order_reference` — только случайный id покупки.
