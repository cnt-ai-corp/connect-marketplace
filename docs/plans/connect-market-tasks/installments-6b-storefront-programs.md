# ТЗ installments-6b: программы и итог рассрочки на витрине
Статус: в работе
Исполнитель: haiku
Репозиторий витрины `connect-market-storefront`, ветка `orch/installments`, рабочая папка указана в задании. Правила: его `AGENTS.md` и `CONNECT_MARKET.md`.

## API маркетплейса (готовится параллельно, формат не менять)
- `GET /api/v3/store/connect/carts/:id/installment_programs` → `{ data: Program[] }`, `Program = { program, title, subtitle, example: { plan_title, down_payment, markup, total_amount, schedule: [{ n, due_date, amount }] } }`. Доступ как у корзины: ключ магазина, токен корзины, вход покупателя. Нет программ → пустой список.
- Создание сессии оплаты принимает `external_data: { program }`.
- `GET /api/v3/store/connect/orders/:id/installment` → `{ data: { program, summary } }` или `{ data: null }`; `summary` null или `{ partner_title, program, plan_title, down_payment, markup, regular_payment, last_due_date, total_amount, schedule }`. Доступ как у заказа.
- Все суммы целые, в копейках. Даты `YYYY-MM-DD`. `total_amount` уже включает `markup`.

## Зона
`src/lib/connect-market/installment-programs.ts` (новый), `src/lib/data/installments.ts`, `src/lib/data/payment.ts` (только шаг 7), `src/lib/data/orders.ts`, `src/components/installments/*`, `src/components/checkout/InstallmentsPaymentForm.tsx`, `src/components/checkout/PaymentSection.tsx`, `src/components/order/PaymentInfo.tsx`, `src/components/account/{OrderList,OrderDetail}.tsx`, `src/app/[country]/[locale]/(checkout)/order-placed/[id]/page.tsx`, `messages/*.json`, тесты рядом. Остальное только читать.

## Шаги
1. `installment-programs.ts`: чтение обоих адресов. Образец прямого запроса: `src/lib/connect-market/connected-apps.ts`, функция `send`. Заголовок токена корзины и вход брать из `getCartOptions`, как `createCheckoutPaymentSession` в `src/lib/data/payment.ts`; для заказа как `getCompletedOrder`. `cache: "no-store"`, таймаут 4 секунды. Ошибка, таймаут или неверный вид ответа → `[]` или `null`, исключение наружу не выходит. Каждую программу проверять отдельно: одна испорченная не прячет остальные. Сумма не целая или отрицательная → программа отброшена.
2. Перевод копеек: одна функция `kopecksToDecimal(minor: number): string` без деления с плавающей точкой (`4800050` → `"48000.50"`). Показ через `useFormatMoney` с валютой корзины или заказа.
3. Новые компоненты в `src/components/installments/`: `InstallmentOption.tsx` (props ровно как `InstallmentOptionProps` в `client_site/app/components/installments/installment-option.tsx` маркетплейса, плюс `currency`) и `InstallmentSummary.tsx`. Без запросов внутри: потом их заменит готовый пакет. Настоящий `input type="radio"`; полоска платежей; даты и суммы; три строки «Цена» (`total_amount − markup`), «Наценка» (0 → «Нет»), «Итого»; подпись «Пример, срок вы выберете на следующем шаге». Стиль соседних блоков витрины. `MethodCard`, `DeclinedNotice`, `ResultCard` нигде не подключены: удалить.
4. `InstallmentsPaymentForm`: программы загружаются, когда способ выбран, и заново при изменении суммы корзины. Пока грузятся: место занято, оформить нельзя. Первая выбрана. Пусто → «Рассрочка сейчас недоступна. Выберите другой способ оплаты», оформить этим способом нельзя, другие способы работают. Выбор хранит форма и передаёт в `onStart(program)`. Ответ прежней загрузки, пришедший после новой, отбросить.
5. `startInstallmentsPayment(cartId, paymentMethodId, program)` передаёт `{ program }` в `createCheckoutPaymentSession`. На сервере проверить формат: `/^[a-z_]{1,20}$/`. Списка разрешённых программ в коде нет.
6. Страницы `order-placed` и заказа в кабинете: если среди платежей заказа есть рассрочка, прочитать итог и показать `InstallmentSummary`. Итога нет → остаётся «Заказ оформлен в рассрочку», ошибки нет. Для других заказов запроса нет.
7. `src/lib/data/payment.ts`: комментарий «Confirms payment and completes…» стоит перед `INSTALLMENT_NOT_PLACED_STATUSES`, вернуть его к `confirmPaymentAndCompleteCart`. Другого в файле не менять.
8. `OrderList.tsx`: для заказа в рассрочку вместо «Оплачено» показать «В рассрочку». Способ оплаты заказа взять через `expand` в `getOrders` (проверить в типах SDK, какие значения есть). Если список не отдаёт платежи с их способом → стоп по этому шагу, описать, остальные выполнить.
9. Тексты во все файлы `messages/`: русский и английский точно, остальные перевести.

## Тесты
Разбор ответа: примеры без наценки и с наценкой (48 000, 2 880, 50 880 ₽), испорченная программа, пустой список, таймаут; `kopecksToDecimal`: 0, 5, 50, 4800050; выбор второй программы доходит до `external_data`; пустой список запрещает только рассрочку; опоздавший ответ отброшен; итог есть и итога нет; список заказов; Stripe, Adyen, PayPal и `direct_to_seller` не изменились и программы не запрашивают.

## Не делать
Не коммитить, не пушить, не менять версии пакетов, не показывать слово Spree. В тестах финансовый партнёр называется «Партнёр».

## Готово, когда
Типы (`npx tsc --noEmit`), `vitest run`, `biome check .`, `check:locales` → exit 0. Независимые запускать параллельно; если тест упал под нагрузкой, повторить его отдельно и указать это в отчёте. Отчёт: чеклист с доказательствами, `git status --porcelain`.
