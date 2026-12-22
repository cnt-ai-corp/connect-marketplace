# ТЗ: кнопка оплаты на витрине закрывается сразу и оживает после «Назад»
Статус: в работе
Исполнитель: implementer (haiku)

## Цель
Два быстрых нажатия «Оплатить» запускают одну оплату. Зависшее сохранение не держит кнопку молча. После возврата «Назад» кнопка снова работает.

## Контекст
Репозиторий витрины. Файл `src/app/[country]/[locale]/(checkout)/checkout/[id]/CheckoutPageContent.tsx`.
- `validateAndPay` делает несколько `await` (номер заявки, сохранения почты и адреса, чтение корзины) и только в конце вызывает `setProcessing(true)`. До этого кнопка активна.
- `await Promise.all(pendingSavesRef.current)` не ограничен по времени.
- Пока `processing` равно `true`, весь блок формы затемнён, кнопка показывает `tc("processing")`.
- При способе «рассрочка» страница уходит по `window.location.assign`. Браузер может вернуть её из памяти кнопкой «Назад» с `processing === true`.
- `withTimeout(promise, ms, fallback)` лежит в `src/lib/utils/with-timeout.ts`.

## Пять правил QR и слабой связи
- Одно действие: прежняя оплата. Новой операции нет, MCP не меняется.
- Ссылка и QR-код: не затрагиваются.
- Связь: хорошая — как раньше; слабая — кнопка сразу закрыта; обрыв — ошибка и живая кнопка.
- Повтор: второе нажатие не делает ни одного запроса.
- Секретов нет.

## Зона ответственности
- `src/app/[country]/[locale]/(checkout)/checkout/[id]/CheckoutPageContent.tsx`
- новый тест `src/app/[country]/[locale]/(checkout)/checkout/[id]/__tests__/pay-lock.test.tsx`
- `messages/{de,en,es,fr,pl,ru}.json`: только новые ключи в разделе `checkout`

## Шаги
1. Переименовать нынешнюю `validateAndPay` в `runPayment`, вернуть из неё `Promise<boolean>`: `true`, только если дошли до `paymentRef.current.submit()`, иначе `false`. Внутренний `setProcessing(true)` убрать.
2. Новая `validateAndPay`: если `payingRef.current` равно `true`, выйти. Иначе `payingRef.current = true`, `setProcessing(true)`, затем `try { submitted = await runPayment() } catch { setError(t("generalError")) } finally { payingRef.current = false; if (!submitted) setProcessing(false) }`. Проверку согласия с правилами (`policyConsent`) оставить до закрытия кнопки.
3. Ожидание сохранений: `withTimeout(Promise.all(pendingSavesRef.current).then(() => true), 15_000, false)`. Получили `false` → `setError(t("paySaveTimeout"))` и вернуть `false`. Оплату не начинать.
4. `useEffect` с событием `pageshow` на `window`: если `event.persisted`, то `payingRef.current = false` и `setProcessing(false)`. Слушатель снимается при размонтировании.
5. Надпись кнопки при `processing && isInstallmentsPayment` → `t("installmentsOpening")`. В остальных случаях при `processing` надпись прежняя.
6. Ключи во всех шести файлах, на своём языке. По-русски: `paySaveTimeout`: «Не удалось сохранить данные. Проверьте связь и попробуйте ещё раз.»; `installmentsOpening`: «Открываем страницу рассрочки…»; `connectionSlow`: «Соединение медленное.»; `installmentsCheckingResult`: «Проверяем результат…». Последние два понадобятся следующему заданию, здесь их только добавить.

## Тесты — написать
1. Два клика подряд, пока сохранение почты не завершено → `submit` вызван один раз. Должен падать до правки.
2. Сразу после первого клика кнопка `disabled`. Должен падать до правки.
3. Не хватает адреса (есть `requirements`) → кнопка снова активна, `submit` не вызван.
4. Сохранение не завершается 15 с (поддельные таймеры) → текст ошибки, кнопка активна, `submit` не вызван.
5. `runPayment` бросил исключение → ошибка и активная кнопка.
6. Событие `pageshow` с `persisted: true` при закрытой кнопке → кнопка активна. С `persisted: false` → ничего не меняется.
7. Рассрочка выбрана и идёт отправка → надпись `installmentsOpening`.

Образец подмен: `account-without-email.test.tsx` в той же папке.

## ✅ Делать
- [ ] `npx vitest run --maxWorkers=2 --testTimeout=60000` по новому файлу, `account-without-email.test.tsx` и другим тестам этой папки
- [ ] `npx tsc --noEmit`, `pnpm run check`, `pnpm run check:locales`

## ❌ Не делать
- [ ] не менять `PaymentSection.tsx`, `InstallmentsPaymentForm.tsx` и другие файлы вне зоны: их правит следующее задание
- [ ] не менять порядок шагов оплаты и правило выбора почты: это деньги покупателя
- [ ] не коммитить, не пушить, не трогать `pnpm-lock.yaml`

## Стоп-условие
Шаг противоречит коду или нужен файл вне зоны → остановись и сообщи.

## Готово, когда
- все проверки → exit 0; `git status --porcelain` показывает только файлы зоны

## Отчёт
Чеклист всех пунктов с доказательствами, изменённые файлы, отклонения, что не сделано. Сжато.
