# ТЗ: рассрочка на витрине маркетплейса при слабой связи
Статус: в работе
Исполнитель: haiku

## Цель
При обрыве, зависании или сбое сервера покупатель видит честное состояние и продолжает ту же покупку. Витрина не пишет «недоступно» или «ошибка оплаты», если исход неизвестен.

## Пять правил (AGENTS.md, пункт 12)
- Одна операция: используются прежние методы API, новых нет. MCP не затронут.
- Ссылка и QR: страница оплаты вне этого ТЗ.
- Связь: хорошая работает как раньше; слабая и обрыв описаны ниже; без сети у покупателя видно «Не удалось связаться» и повтор. Без сети у обоих покупка не завершается.
- Повтор: сервер на повтор создания отдаёт тот же открытый договор, поэтому повторное нажатие безопасно.
- QR здесь не создаётся.

## Контекст (репозиторий витрины)
- `src/lib/connect-market/installment-programs.ts`, `fetchInstallmentPrograms`: любой сбой превращается в пустой список.
- `src/components/checkout/InstallmentsPaymentForm.tsx`: пустой список показывается как «Рассрочка сейчас недоступна», повтора нет.
- `src/lib/data/utils.ts`, `errorText`: при ответе 500 покупатель видит английский текст ошибки.
- `src/lib/data/payment.ts`, `confirmPaymentAndCompleteCart`: сбой связи возвращается как ошибка оплаты.
- `confirm-payment/[id]/page.tsx`: `confirm()` без `catch`, при обрыве остаётся вечный индикатор; через 2 минуты проверки прекращаются.
- `src/components/installments/InstallmentSummary.tsx`: в узкой колонке суммы платежей наезжают друг на друга.

## Зона ответственности
- `src/lib/connect-market/installment-programs.ts`
- `src/lib/data/installments.ts`, `src/lib/data/payment.ts`, `src/lib/data/utils.ts`
- `src/components/checkout/InstallmentsPaymentForm.tsx`
- `src/components/installments/InstallmentSummary.tsx`
- `src/app/[country]/[locale]/(checkout)/confirm-payment/[id]/page.tsx`
- `messages/*.json`
- тесты этих файлов, новые и существующие

## Шаги
1. `fetchInstallmentPrograms` и `listInstallmentPrograms` возвращают `InstallmentProgram[] | null`. `null`: сеть, тайм-аут, статус не 2xx, `data` не массив, исключение. `[]`: сервер ответил пустым списком, все программы отброшены или корзина оптовая.
2. `InstallmentsPaymentForm`: отдельное состояние «не загрузилось» (ответ `null` или отказ вызова). Показать `installmentsLoadFailed` и кнопку `installmentsRetry` высотой не меньше 44px (`min-h-11`), она загружает список заново. `installmentsNoPrograms` остаётся только для `[]`. `confirmPayment` в состоянии «не загрузилось» возвращает `installmentsLoadFailed`.
3. `InstallmentsPaymentForm`: зависший вызов не должен ждать вечно.
   - `onStart` в `try/catch`; при исключении вернуть `{ error: t("installmentsStartUnknown") }`;
   - `onStart` без ответа 30 с: вернуть `{ error: t("installmentsStartTimeout") }`, поздний ответ не использовать;
   - `listInstallmentPrograms` без ответа 30 с: состояние «не загрузилось». Кнопка «Повторить» в этом случае вызывает `window.location.reload()`: серверные действия Next.js выполняются по очереди, и новый вызов ждал бы зависший.
4. `errorText` (общая функция, изменение для всех вызовов намеренное): если у ошибки есть числовое поле `status` и оно не меньше 500, вернуть перевод `fallbackKey`. Остальное поведение прежнее.
5. `confirmPaymentAndCompleteCart`, только если есть `sessionId` и нет `redirectResult`:
   - `verifiedSurface === "unverified"` → `{ success: false, pending: true, status: "unknown" }`;
   - исключение, которое является `TypeError`, имеет `name` `TimeoutError` или `AbortError`, либо `status` 429 или не меньше 500 → такой же ответ;
   - `getCart` вернул `null` и `completedOrder` тоже `null` → такой же ответ: без подтверждения сервера «Спасибо за заказ» не показываем;
   - `paymentSessions.complete` бросил ошибку со статусом 4xx → прочитать сессию тем же клиентом, `paymentSessions.get(id, sessionId, options)`. Способ оплаты рассрочка (`resolveGatewayId(...) === "installments"`) и статус не из `INSTALLMENT_NOT_PLACED_STATUSES` → такой же ответ. Сессия не прочиталась из-за сети, 429 или 5xx → такой же ответ. Иначе прежняя ошибка. Причина: недоступный сервер рассрочки приходит как 422;
   - рассрочка уже `completed`, а `completeCheckoutOrder` вернул неуспех → такой же ответ: договор подписан, говорить об ошибке оплаты нельзя.
   Сеть, 429 и 5xx дают `unknown` для любого возврата с `sessionId`, включая Stripe: исход там так же неизвестен. Это намеренно, старые тесты на прежнее поведение в этих случаях можно поправить. Adyen с `redirectResult` и ошибки 4xx других способов оплаты работают как раньше.
6. `confirm-payment/[id]/page.tsx`:
   - исключение из `confirm()` считать ответом `pending` со `status: "unknown"`, если в адресе есть `session` и нет `redirectResult`; иначе как ошибка `paymentError`;
   - при `unknown` показывать `installmentsChecking`, а не `installmentsSigned`;
   - `confirm()` без ответа 30 с: `unknown`, автоматические проверки прекратить и сразу показать блок с кнопкой, как после 2 минут;
   - проверять каждые 3 с первые 2 минуты, затем каждые 15 с до 10 минут с начала, потом остановиться;
   - после 2 минут показывать `installmentsContinuing`, ссылку «Перейти к заказам» (`inline-flex min-h-11 items-center`), кнопку `installmentsRefresh` (`min-h-11`) и `installmentsLastChecked` со временем последней проверки `ЧЧ:ММ` в языке страницы;
   - кнопка вызывает `window.location.reload()`: страница сама проверит статус заново;
   - возврат на вкладку (`visibilitychange`, состояние `visible`): если вызов завис, перезагрузить страницу; иначе сразу одна проверка, в том числе после остановки. Одновременно идёт не больше одной проверки;
   - успех и окончательный отказ ведут себя как раньше в любой момент;
   - таймер и обработчик снимаются при уходе со страницы.
7. `InstallmentSummary`: сетка платежей `grid-cols-[repeat(auto-fit,minmax(6.5rem,1fr))]` вместо `grid-cols-2 sm:grid-cols-4`, у суммы `whitespace-nowrap`.
8. Тексты в `checkout`, русские дословно, остальные языки перевести по смыслу:
   - `installmentsLoadFailed`: «Не удалось загрузить условия рассрочки.»
   - `installmentsRetry`: «Повторить»
   - `installmentsStartUnknown`: «Не удалось связаться с сервером. Попробуйте ещё раз.»
   - `installmentsStartTimeout`: «Сервер не ответил. Обновите страницу и попробуйте ещё раз.»
   - `installmentsChecking`: «Проверяем оформление…»
   - `installmentsRefresh`: «Обновить статус»
   - `installmentsLastChecked`: «Последняя проверка: {time}»

## Тесты
Каждый должен падать на коде до правки. Для пунктов 1–8 показать падение.
1. Сервер ответил 500, оборвался, ответил не списком: видно `installmentsLoadFailed` и «Повторить», нет `installmentsNoPrograms`.
2. «Повторить» после сбоя показывает программы.
3. Пустой список: `installmentsNoPrograms`, кнопки повтора нет.
4. `onStart` бросил исключение: показан `installmentsStartUnknown`, повторное нажатие с успехом открывает адрес.
5. Ошибка со `status: 500` не показывает свой английский текст; ошибка со `status: 422` показывает свой.
6. `confirmPaymentAndCompleteCart`: `TypeError`, 503 и `unverified` с `sessionId` дают `pending/unknown`; с `redirectResult` ответ прежний; рассрочка завершена, а завершение заказа не удалось, даёт `pending/unknown`.
7. Страница: первое обращение бросило исключение, второе успешно → переход на `order-placed`; перехода на `checkout` не было.
8. Страница: после 2 минут проверки продолжаются раз в 15 с; после 10 минут остановлены; возврат на вкладку делает одну проверку; кнопка перезагружает страницу; время последней проверки видно.
10. Обещание, которое никогда не завершается, для `listInstallmentPrograms`, `onStart` и `confirm()`: через 30 с виден свой текст, а не вечная загрузка.
11. `getCart` вернул `null`, `getCompletedOrder` бросил ошибку: ответ `pending/unknown`, перехода на `order-placed` нет.
12. `complete` ответил 422, а сессия рассрочки `pending`: ответ `pending/unknown`. Сессия Stripe: прежняя ошибка.
9. Окончательный отказ по-прежнему ведёт на `checkout` с `payment_error`.

## Не делать
- [ ] Не менять пакет в `vendor`, `PaymentSection.tsx` и другие способы оплаты.
- [ ] Не писать «оплачено» или «оформлен» до ответа сервера о завершении.
- [ ] Не коммитить и не пушить.

## Стоп-условие
Нужен файл вне зоны, шаг невыполним или падает чужой тест: остановись и сообщи.

## Готово, когда
- `npm run check`, `npm run check:locales`, `npx tsc --noEmit`, `npm test` проходят.
- `git status --porcelain` показывает только файлы зоны.

## Отчёт
Чеклист по шагам и тестам с доказательством: команда и итоговая строка, падение до правки. Отклонения. Что не сделано.
