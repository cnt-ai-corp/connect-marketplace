# ТЗ: витрина, загрузка рассрочки не держит покупку и не молчит
Статус: в работе
Исполнитель: implementer (haiku)

## Цель
Зависший список условий рассрочки не задерживает обычную оплату. Ожидание показано по этапам. Блок рассрочки выглядит частью витрины.

## Контекст
Репозиторий витрины. Правила этапов: 1 с — скелет, 6 с — «Соединение медленное» и «Повторить», 15 с — ошибка у чтения и «Проверяем результат» у записи.
- `src/components/checkout/InstallmentsPaymentForm.tsx`: список грузит `listInstallmentPrograms(cartId)` — server action. Браузер выполняет такие вызовы по очереди: пока один висит, остальные, в том числе обычная оплата, ждут. Поэтому «Повторить» после таймаута сейчас перезагружает страницу. Сроки `LOAD_TIMEOUT_MS` и `START_TIMEOUT_MS` — 30 с.
- `src/lib/data/installments.ts`: `listInstallmentPrograms` возвращает список, `[]` или `null` (не удалось прочитать). Доступ к корзине берётся из cookie.
- `src/app/api/installments/return/route.ts` — образец обработчика маршрута.
- Оформление (`onStart`) остаётся server action: это запись, отменять и повторять её вслепую нельзя.
- `CheckoutPageContent.tsx`: `runPayment` вызывает `await paymentRef.current.submit()` и не смотрит на ответ. `submit` в `PaymentSection.tsx` возвращает `{ error?: string }` и в двух случаях (нет корзины, не выбран способ) не открывает кнопку сам.
- Ключи `connectionSlow`, `installmentsCheckingResult`, `installmentsOpening`, `installmentsRetry`, `installmentsLoading`, `installmentsLoadFailed` в `messages/*.json` уже есть. Новых не добавлять.
- Адрес страницы рассрочки появляется только в ответе на оформление. До него адреса нет, и придумывать его нельзя.
- Блок `@cnt-ai/connect-installments` задаёт `--cnt-inst-*` прямо на `.cnt-inst-option`, `.cnt-inst-result`, `.cnt-inst-declined`.

## Пять правил QR и слабой связи
- Одно действие: прежние вызовы сервера. MCP не нужен: договор подписывает сам покупатель.
- Ссылка: обычная ссылка на полученный адрес, если переход не случился. QR-код — отдельное задание.
- Связь: хорошая — скелета не видно; слабая — этапы; обрыв — ошибка и «Повторить»; сервер недоступен — остальные способы оплаты работают.
- Повтор: повторяется только чтение. Прежний запрос отменяется.
- Ответ маршрута не кэшируется, личных данных в адресе нет.

## Зона ответственности
- новый `src/app/api/installments/programs/route.ts` и тест рядом, в `__tests__/`
- новый `src/lib/utils/loading-stage.ts` и тест к нему
- `src/components/checkout/InstallmentsPaymentForm.tsx` и тесты `src/components/checkout/__tests__/InstallmentsPaymentForm*.test.tsx`
- `src/components/checkout/__tests__/PaymentSection.installments.test.tsx` (только подмены загрузки)
- `src/app/[country]/[locale]/(checkout)/checkout/[id]/CheckoutPageContent.tsx` (только шаг 6) и `__tests__/pay-lock.test.tsx`
- `src/app/globals.css` (только правило блока)

## Шаги
1. `route.ts`, `GET`: параметр `cart` обязателен, строка вида `^cart_[A-Za-z0-9]+$`, иначе 400. Вызвать `listInstallmentPrograms(cart)`. `null` → 503 без тела. Иначе `Response.json({ programs })`. Во всех ответах `Cache-Control: private, no-store`. Если образец номера корзины в коде другой, остановись и сообщи.
2. `loading-stage.ts`: `stageAt(elapsedMs)`: меньше 1000 → `quiet`, меньше 6000 → `skeleton`, меньше 15000 → `slow`, иначе `late`. Хук `useLoadingStage(active, restartKey)`: таймеры на 1000, 6000 и 15000 мс, при смене `active` или `restartKey` начинает заново, при размонтировании снимает таймеры, при `active === false` возвращает `quiet`.
3. `InstallmentsPaymentForm`, загрузка: `fetch('/api/installments/programs?cart=' + encodeURIComponent(cartId), { signal })` с `AbortController` и сроком 15 с через `setTimeout`. `AbortSignal.timeout` не использовать: его нет в старых Safari. Не 200, ошибка, срок или ответ без массива → `loadError`. Смена суммы, «Повторить» и размонтирование отменяют прежний запрос. Перезагрузку страницы и состояние `timeout` убрать.
4. Вид загрузки: одна плашка `min-h-48` с `aria-busy="true"` на всех этапах. `quiet` → без текста. `skeleton` → `animate-pulse motion-reduce:animate-none` и `installmentsLoading` с `role="status"`. `slow` → `connectionSlow` с `role="status"` и кнопка `installmentsRetry`.
5. Оформление: пока ждём `onStart`, форма показывает под списком `role="status"`: с 6 с `connectionSlow`, с 15 с `installmentsCheckingResult`. Кнопки повтора здесь нет. Срок 30 с и тексты после него не менять. После `window.location.assign` запомнить адрес, и если через 6 с страница ещё открыта, показать обычную ссылку с этим адресом и текстом `installmentsContinue`. Событие `pageshow` с `persisted` убирает ссылку и статус. Контейнер формы на время оплаты не принимает нажатия, поэтому у ссылки класс `pointer-events-auto`.
6. `CheckoutPageContent`, `runPayment`: `const result = await paymentRef.current.submit(); return !result?.error;`. Комментарий рядом поправить под новое поведение.
7. `globals.css`: `:root .cnt-inst-option, :root .cnt-inst-result, :root .cnt-inst-declined` → `--cnt-inst-text: #111827; --cnt-inst-text-muted: #6b7280; --cnt-inst-border: #e5e7eb; --cnt-inst-border-selected: #111827; --cnt-inst-accent: #111827`. Это серая гамма остальной страницы оплаты. Скругления не менять.

## Тесты — написать
1. Маршрут: список → 200; пустой → 200 и `[]`; `null` → 503; плохой номер → 400 и чтения не было; заголовок `no-store`.
2. `stageAt`: 0, 999, 1000, 5999, 6000, 14999, 15000.
3. Загрузка идёт через `fetch`, server action не вызывается. Должен падать до правки.
4. Запрос висит: статус на 1-й секунде, «медленно» и «Повторить» на 6-й, ошибка на 15-й. «Повторить» отменяет прежний запрос, поздний ответ прежнего не показан.
5. Размонтирование при висящем запросе → `signal.aborted`.
6. Оформление висит: тексты на 6-й и 15-й секунде, `onStart` вызван один раз.
7. Переход не случился за 6 с → ссылка ровно на полученный адрес; `pageshow` с `persisted` её убирает.
8. `submit` вернул `{ error }` → кнопка оплаты активна. Должен падать до правки.

## ✅ Делать
- [ ] `npx vitest run --maxWorkers=2 --testTimeout=60000` по файлам зоны, `npx tsc --noEmit`, `pnpm run check`, `pnpm run check:locales`

## ❌ Не делать
- [ ] не менять `PaymentSection.tsx`, `src/lib/data/*` и `messages/*`
- [ ] не отменять и не повторять оформление: это запись
- [ ] не менять пакет блока
- [ ] не коммитить, не пушить, не трогать `pnpm-lock.yaml`

## Стоп-условие
Шаг противоречит коду или нужен файл вне зоны → остановись и сообщи.

## Готово, когда
- все проверки → exit 0; `git status --porcelain` показывает только файлы зоны

## Отчёт
Чеклист всех пунктов с доказательствами, изменённые файлы, отклонения, что не сделано. Сжато.
