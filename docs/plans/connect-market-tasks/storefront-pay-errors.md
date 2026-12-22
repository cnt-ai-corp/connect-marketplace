# ТЗ: кнопка оплаты всегда объясняет отказ и не ждёт вечно
Статус: в работе
Исполнитель: implementer (haiku)

## Цель
Если оплата не началась, покупатель видит причину один раз. Каждый шаг до оплаты имеет срок.

## Контекст
Репозиторий витрины, `src/app/[country]/[locale]/(checkout)/checkout/[id]/CheckoutPageContent.tsx`.
- `runPayment` возвращает `!result?.error`, но текст `result.error` не показывает. `submit` в `PaymentSection.tsx` часть ошибок показывает сама через `setGatewayError` внутри карточки способа оплаты, а часть только возвращает: нет корзины, не выбран способ, не сохранился платёжный адрес.
- Форма закрыта с первого нажатия, а `purchaseOrderRef.current.flush()`, запись почты `updateOrderAddresses` и `getCheckoutOrder` не ограничены по времени.
- `withTimeout(promise, ms, fallback)` — `src/lib/utils/with-timeout.ts`. Тексты `paySaveTimeout` и `failedToLoadCheckout` есть в `messages/*.json`.

## Пять правил QR и слабой связи
- Одно действие: прежняя оплата, MCP не меняется. Ссылок и QR-кода нет. Секретов нет.
- Связь: срок 15 с на каждый шаг до оплаты, затем текст и живая кнопка.
- Повтор: таймаут записи — неизвестный исход, поэтому следующее нажатие сначала перечитывает корзину.

## Зона ответственности
- `CheckoutPageContent.tsx` и тесты в его папке `__tests__/`
- `src/components/checkout/PaymentSection.tsx`: только возвращаемое значение `submit` и его тип
- тесты `src/components/checkout/__tests__/PaymentSection*.test.tsx`

## Шаги
1. `submit` возвращает `{ error?: string; shown?: boolean }`. `shown: true` ставится там, где перед возвратом этой же ошибки вызван `setGatewayError` с непустым текстом. Больше в `submit` ничего не менять.
2. `runPayment`: если `result.error` есть и `result.shown` не `true` → `setError(result.error)`.
3. Срок 15 с через `withTimeout` на `flush()`, на `updateOrderAddresses` в `runPayment` и на `getCheckoutOrder`. По сроку: у первых двух → `setError(t("paySaveTimeout"))`, у третьего → `setError(t("failedToLoadCheckout"))`; вернуть `false`.
4. `needsCartReloadRef`: ставится в `true`, если вышел срок у сохранений, `flush` или записи почты. При следующем нажатии `runPayment` после ожидания сохранений и до сравнения почты читает корзину через `getCheckoutOrder` (срок 15 с), кладёт её в `cartRef.current` и `setCart`, затем сбрасывает флаг. Корзину прочитать не удалось → `failedToLoadCheckout`, `false`.

## Тесты — написать
1. `submit` вернул `{ error: "x" }` → текст «x» на странице один раз, кнопка активна. Должен падать до правки.
2. `submit` вернул `{ error: "x", shown: true }` → верхней ошибки нет, кнопка активна.
3. Способ оплаты не выбран (настоящий `PaymentSection`) → ответ с `error` без `shown`.
4. Ошибка шлюза → ответ с `shown: true`.
5. Каждый из трёх шагов висит → через 15 с текст, кнопка активна, `submit` не вызван.
6. После таймаута записи почты следующее нажатие читает корзину до сравнения почты. Почта в ней уже новая → повторной записи нет.

## ✅ Делать
- [ ] `node_modules/.bin/vitest run --maxWorkers=2 --testTimeout=60000` по файлам зоны, `tsc --noEmit`, `biome check .`

## ❌ Не делать
- [ ] не менять порядок шагов оплаты, правило выбора почты и `messages/*`
- [ ] не ограничивать по времени сам `submit`: это оплата
- [ ] не коммитить и не пушить

## Стоп-условие
Шаг противоречит коду или нужен файл вне зоны → остановись и сообщи.

## Готово, когда
- все проверки → exit 0; `git status --porcelain` показывает только файлы зоны

## Отчёт
Чеклист всех пунктов с доказательствами, изменённые файлы, отклонения, что не сделано. Сжато.
