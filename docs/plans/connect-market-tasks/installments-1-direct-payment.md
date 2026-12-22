# ТЗ installments-1: оплата по договорённости и запрет двойной выплаты
Статус: в работе
Исполнитель: haiku
Сначала прочитать `installments-0-contract.md`.

## Цель
Способ оплаты «По договорённости с продавцом» для market.cnt.me; за заказы, оплаченные продавцу напрямую, маркетплейс не начисляет выплату.

## Зона ответственности (пути от `deploy/connect-market/server/`)
- создать `app/models/connect_market/{single_seller,paid_to_seller}.rb`, `app/models/connect_market/payment_methods/{direct_to_seller,guard_direct_placement}.rb`, `config/initializers/connect_market_direct_payments.rb`, `lib/tasks/connect_market_direct_payment.rake`, `spec/models/connect_market/{single_seller,paid_to_seller}_spec.rb`, `spec/requests/connect_market/direct_payment_spec.rb`;
- изменить `app/models/connect_market/seller_sites/block_transfer.rb`.

## Шаги
1. `SingleSeller` и `PaidToSeller` по контракту. Как читать части: `spree/core/app/services/spree/carts/partition_by_seller.rb`. Проверить, что он работает и для корзины, и для размещённого заказа; если для корзины нет, взять `seller_id` товаров строк.
2. `ConnectMarket::PaymentMethods::DirectToSeller < Spree::PaymentMethod::Check`: `paid_to_seller?` → true; `self.api_type` → `'direct_to_seller'`; `available_for_order?(purchase)` → `super && SingleSeller.for(purchase).present?`.
3. Инициализатор регистрирует класс в списке способов оплаты приложения так же, как `spree/providers/stripe/lib/spree_stripe/engine.rb:11`, но из `config.after_initialize`, без повторов при перезагрузке.
4. `BlockTransfer#call`: условие `ConnectMarket::PaidToSeller.order?(workflow.order)` вместо `SiteOrder.exists?`. Ошибка и текст прежние.
5. `ConnectMarket::PaymentMethods::GuardDirectPlacement` (файл `app/models/connect_market/payment_methods/guard_direct_placement.rb`), hook `carts.complete.validate`: среди `payments.valid` корзины есть `DirectToSeller`, а `SingleSeller.for(cart)` вернул nil → `errors.add` и `reject!`, как в `block_transfer.rb`, текст «Оплата по договорённости доступна для товаров одного продавца». Почему: после выбора способа можно добавить второго продавца или баланс. Как читать корзину в hook, смотри объявление hook в `spree/core/app/workflows/spree/carts/complete.rb`. Регистрация в своём инициализаторе.
6. Rake `connect_market:direct_payment:enable`: находит или создаёт в `Spree::Store.default` один `DirectToSeller` (`name: 'По договорённости с продавцом'`, `description: 'Продавец свяжется с вами и согласует оплату и доставку.'`, `active: true`, `storefront_visible: true`, `capture_method: 'manual'`). Повторный запуск ничего не создаёт. Печатает prefixed id.

## Тесты
1. Один продавец → продавец; два → nil; товар без продавца → nil; баланс магазина применён → nil.
2. Покупатель через Store API корзины: способ виден у корзины одного продавца и не виден у двух; заказ размещается, `payment_status` `authorized`.
3. Отгрузка такого заказа проходит, `Spree::SellerTransfer` не создан. Обычный заказ с другим способом оплаты начисление получает.
4. Заказ через `connect_site_orders` по-прежнему без начисления.
5. Rake дважды: одна запись.
6. Способ выбран, затем добавлен товар второго продавца: оформление отклонено, заказа нет.
7. Заказ отменяется продавцом или сотрудником обычным путём.

## Готово, когда
`ruby -c` каждого файла → `Syntax OK`; `git status --porcelain` только из зоны.
