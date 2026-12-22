# ТЗ installments-5b: программы на сайте MOVLAEV
Статус: в работе
Исполнитель: haiku
Зона: только `client_site/**`. Макеты: `deploy/connect-market/docs/design/installments/`.

## API маркетплейса (пишется параллельно, формат не менять)
- `POST /connect/installments/programs`, тело `{ items }` → `{ data: Program[] }`; `Program = { program: 'bnpl' | 'murabaha', title, subtitle, example: { plan_title, down_payment, markup, total_amount, schedule: [{ n, due_date, amount }] } }`, суммы в копейках.
- `POST /connect/installments` принимает ещё `program`.
- `GET /connect/installments/:token` отдаёт ещё `program`, `continue_url` (строка или null) и `summary` (null или `{ partner_title, program, plan_title, down_payment, markup, regular_payment, last_due_date, total_amount, schedule }`).
Старый ответ без новых полей не ошибка: программ нет, `summary` нет.

## Шаги
1. Исправить: `data(..., { headers })` в loader `cart.tsx` и `installment.tsx` не попадает в заголовки страницы сам. Экспортировать `headers({ loaderHeaders })`, который передаёт `Cache-Control`. Проверить настоящим запросом к собранному серверу: с cookie `installment_preview` ответ `/cart` несёт `private, no-store`.
2. `resultCopy`: незнакомый `status` → как `checking`.
3. Resource-маршрут `installment/programs` (POST): проверки как в `installment-start.ts`, свой лимит, `no-store`. Ошибка или таймаут 4 с → `{ programs: [] }`.
4. Компоненты в `app/components/installments/` с props из этого списка, без запросов внутри; потом их заменит готовый пакет:
```ts
type Payment = { n: number; dueDate: string; amount: number }
type InstallmentOptionProps = { program: Program; title: string; subtitle: string; example: { planTitle: string; downPayment: number; markup: number; totalAmount: number; schedule: Payment[] }; name: string; value: string; checked: boolean; disabled?: boolean; onSelect?: (value: string) => void }
type InstallmentResultProps = { merchantReference: string; summary: { partnerTitle: string; program: Program; planTitle: string; downPayment: number; markup: number; regularPayment: number; lastDueDate: string; totalAmount: number; schedule: Payment[] }; deliveryText?: string; continueUrl: string; scheduleUrl?: string }
type InstallmentDeclinedProps = { state: 'open' | 'processing' | 'closed'; resumeUrl?: string }
```
   Перевод из ответа API в эти props — в `app/lib/installment-view.ts`.
5. Страница `installment`: карточка на каждую программу по макету (настоящий `input type="radio"`, полоска платежей, суммы и даты из `example`, подпись «Пример, срок вы выберете на следующем шаге»). Первая выбрана. Программ нет → «Рассрочка сейчас недоступна» и ссылка в корзину. Выбранная программа уходит в `start` и входит в состав для `key`.
6. Страница результата: `waiting` с `continue_url` → «Рассрочка не оформлена, заказ сохранён», кнопка «Продолжить» на `continue_url` (только `https`); `finishing`, `checking` → «Оформление проверяется», кнопок оплаты нет; `declined` → «Рассрочка не оформлена, заказ сохранён. Выберите другой способ»; `completed` → «Заказ N оформлен в рассрочку» с итогом из `summary`, если он есть. Опрос продолжать и при `waiting`.
7. `privacy.tsx`: добавить, что договор рассрочки оформляется на странице Connect и там действуют её правила; «удалит» заменить на «попросит маркетплейс удалить их».

## Тесты
Каждый шаг: заголовки, незнакомый статус, пустой список, не-https `continue_url`, `summary` нет, смена программы меняет `key`; прежние тесты проходят. Название финансового партнёра в тестах: «Партнёр».

## Готово, когда
Типы, тесты, сборка и Biome → exit 0, запускать параллельно. Отчёт: чеклист с доказательствами, `git status --porcelain`.
