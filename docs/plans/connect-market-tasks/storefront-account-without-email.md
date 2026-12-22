# ТЗ: витрина для покупателя без почты
Статус: в работе
Исполнитель: implementer (haiku)

## Цель
Покупатель без почты в Connect ID не видит служебный адрес и может указать почту для заказа, если хочет.

## Контекст
Репозиторий витрины. Служебный адрес определяет `isSyntheticEmail` из `src/lib/synthetic-email.ts`.
- `src/app/[country]/[locale]/(wholesale)/wholesale/_components/WholesaleGate.tsx`, строки 90–112: имя и почта берутся из `customer.email` без проверки.
- `WholesaleApplicationPending.tsx` рядом: строка почты и строка `pending.support` с адресом-заглушкой на `example.com`.
- `src/components/checkout/AddressSection.tsx`: при служебной почте аккаунта вместо поля стоит текст `accountWithoutEmail`.
- `src/app/[country]/[locale]/(checkout)/checkout/[id]/CheckoutPageContent.tsx`, `validateAndPay`: перед оплатой почта аккаунта записывается поверх почты корзины.

## Зона ответственности
Можно менять и создавать только эти четыре файла и тесты к ним: `src/components/checkout/__tests__/AddressSection.test.tsx`, новый `src/app/[country]/[locale]/(wholesale)/wholesale/_components/__tests__/account-without-email.test.tsx` и существующий тест `CheckoutPageContent`, если он есть (если нет — создать `(checkout)/checkout/[id]/__tests__/account-without-email.test.tsx`).
Нужен другой файл → стоп, сообщить.

## Шаги
1. `WholesaleGate.tsx`: `const visibleEmail = isSyntheticEmail(customer.email) ? undefined : customer.email`. Имя: полное имя, иначе `visibleEmail`. В `WholesaleApplicationPending` передать `customerName` и `email`, оба могут быть `undefined`. В `WholesaleHeader` имя уже необязательное.
2. `WholesaleApplicationPending.tsx`: `customerName?: string`, `email?: string`. Строка с именем и строка с почтой показываются, только если значение есть. Если нет обоих, не показывать весь `<dl>`. Абзац с иконкой `Mail` и `pending.support` удалить вместе с неиспользуемым импортом. Файлы переводов не трогать.
3. `AddressSection.tsx`:
   - `const realAccountEmail = accountEmailIsSynthetic ? undefined : accountEmail`. `hasAccountEmail` и `email` считаются от `realAccountEmail`: `email = realAccountEmail || typedEmail`. Порядок объявлений поправить.
   - `resolveEmail`: непустой ввод → он; иначе для вошедшего → `accountEmail ?? ""`; иначе прежняя логика гостя. Добавить `accountEmail` в зависимости.
   - В эффекте первого автосохранения условие `!email.trim()` заменить на `!resolveEmail(email)`, добавить `resolveEmail` в зависимости.
   - Поле почты показывать всегда. Подпись: `emailAddress`, если вошедший и почта не служебная, иначе `emailOptional`. Под полем при служебной почте аккаунта показать `<p>` с `accountWithoutEmail`, только пока поле пустое.
4. `CheckoutPageContent.tsx`: почту аккаунта записывать, если она отличается от почты корзины и при этом она настоящая или у корзины почты нет. Почту, которую ввёл покупатель со служебным адресом, не затирать.

## Тесты — написать
1. Оптовая заявка: служебная почта не видна ни в имени, ни в строке почты; настоящая видна; адреса `example.com` на странице нет.
2. `AddressSection`, вошедший со служебной почтой: поле есть, доступно и пустое; ввод почты и уход с поля сохраняют введённую почту.
3. То же, поле пустое, есть сохранённый адрес: автосохранение уходит со служебной почтой аккаунта, телефон обязателен.
4. Вошедший с настоящей почтой: поле заблокировано, поведение прежнее.
5. Оплата: корзина с введённой почтой и служебный аккаунт → почта корзины не меняется; корзина без почты → пишется почта аккаунта; настоящий аккаунт с другой почтой в корзине → пишется почта аккаунта.

Тесты 1, 2 и первый случай 5 должны падать до правки.

## ✅ Делать
- [ ] запускать только свои тесты: `npx vitest run <файлы> --maxWorkers=2` — машина загружена, полный прогон идёт в CI
- [ ] `pnpm run check`, `pnpm run check:locales`, `npx tsc --noEmit`

## ❌ Не делать
- [ ] не менять переводы и файлы вне зоны — их правит другой исполнитель
- [ ] не показывать служебный адрес покупателю
- [ ] не коммитить, не пушить, не менять `pnpm-lock.yaml`
- [ ] не рефакторить то, чего нет в шагах

## Стоп-условие
Шаг противоречит коду или нужен файл вне зоны → остановись и сообщи.

## Готово, когда
- перечисленные проверки → exit 0, свои тесты → 0 failed
- `git status --porcelain` показывает только файлы зоны

## Отчёт
Чеклист всех пунктов с доказательствами, изменённые файлы, отклонения, что не сделано. Сжато.
