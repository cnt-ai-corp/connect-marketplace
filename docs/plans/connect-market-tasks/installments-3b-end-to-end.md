# ТЗ installments-3b: полный путь покупки и резерв
Статус: в работе
Исполнитель: haiku
Сначала прочитать `installments-0-contract.md` и `installments-3-lifecycle.md`.

## Зона (пути от `deploy/connect-market/server/`)
- `app/models/connect_market/installments/hold.rb`;
- `spec/models/connect_market/installments/lifecycle/{hold,unwind,handover}_spec.rb`;
- новый `spec/requests/connect_market/installments_journey_spec.rb`.
Остальное только читать. Ошибка в другом файле → не обходить, описать место, вывод и причину.

## Шаги
1. `Hold.extend`: сейчас пустой результат `Reserve` считается нехваткой товара. `Reserve` не создаёт резерв и там, где он не нужен (`spree/core/app/services/spree/stock_reservations/reserve.rb`, `build_targets`): вариант без учёта остатка, предзаказ, полка с `backorderable`. Правило: пустой результат → `false`, только если хотя бы одну позицию нельзя отдать. Считать суммой по варианту через `Spree::Stock::Quantifier.new(variant, excluded_order: owner).can_supply?`, образец `guard_placement.rb`, `short_of_stock?`. Настройка `stock_reservations_enabled` выключена → `true`, если остатка хватает.
2. `installments_journey_spec.rb`: полный путь через HTTP Store и Seller API. Подготовка корзины, доставки продавца, оформления и отгрузки: `direct_payment_spec.rb` (`add_item`, `guest_cart`, `prepare_delivery`, `ship`). Магазин в RUB. Создание и завершение сессии: `POST /api/v3/store/carts/:id/payment_sessions` и `PATCH .../complete`, точные пути взять из `spree/api/config/routes.rb`. Подменять только шлюз (`FakeInstallmentsClient`). `Hold`, `Unwind`, `Sync`, guards и workflow настоящие. Состояния платежа и заказа напрямую в базу не писать.

## Тесты
1. `hold_spec`: без учёта остатка → `true`; `backorderable` → `true`; остатка нет → `false`; резервы выключены и товар есть → `true`.
2. `unwind_spec`: `cancel` поднимает `Refused` → `attention` равен `cancel_refused`, договор локально не закрыт. `handover_spec`: `fulfill` поднимает `Refused` → `handover_refused`, платёж не списан.
3. Путь: корзина → сессия → шлюз `completed` → завершение сессии → один размещённый заказ, платёж авторизован и не списан, резерв снят, остаток учтён. Повтор завершения и вебхук после него второго заказа и платежа не создают.
4. Отправка двумя посылками (две полки или разделение отгрузки) → один `fulfill`, платёж списан один раз на всю сумму, `SellerTransfer` нет.
5. Корзину изменили после подписи → заказа нет, `cancel` вызван. Товар выкуплен после истечения резерва → заказа нет, `cancel` вызван, корзина доступна.
6. Отмена заказа продавцом до отправки → один `cancel` в шлюзе, заказ отменён, товар вернулся на полку, денег никому не начислено.
7. После отправки: возврат отклонён с текстом «Возврат после отправки оформляет магазин».
8. Рассрочка отклонена → корзина жива, оплата другим способом проходит, резерв рассрочки не мешает.

## Готово, когда
Все спеки `installments` дают `0 failures`, `skip` и `pending` нет, `git status --porcelain` только из зоны.
