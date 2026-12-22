# ТЗ: список «Ждут взноса» в кабинете продавца
Статус: в работе
Исполнитель: haiku

## Цель
Продавец видит в кабинете покупки, по которым покупатель должен передать ему первый взнос, и открывает страницу, где отвечает, получен ли взнос.

## Пять ответов (правило 12)
- **Одна операция.** Список читает `GET /api/v3/seller/connect/installments/down_payments`. Ответ о деньгах даёт только человек на странице рассрочки. Инструмента MCP нет: ответ «получен» нельзя доверять программе.
- **Ссылка.** Кнопка ведёт на `url` из ответа сервера. QR-кода у продавца нет: он уже вошёл в кабинет.
- **Связь.** Хорошая: список обновляется раз в минуту. Слабая: остаётся прежний список и строка «Не удалось обновить». Продавец без сети: то же. Без сети оба: то же, действий в кабинете нет.
- **Повтор безопасен.** Кабинет только читает.
- **Без тайн.** Имени, телефона и адреса покупателя в ответе нет.

## Контекст
- Все пути от `packages/seller-dashboard-starter/src/connect-market/`. Образцы: `installments-client.ts`, `installments-card.tsx`, `installments-rules.ts` и его тест.
- Ответ сервера: `{ data: [{ id, amount, currency, total, expires_at, state, claimed_at, created_at, items: [{ name, quantity }], url }] }`. `amount` в копейках, целое число. `total` — строка с готовой суммой в рублях. `state`: `awaiting` или `not_received`. `url`: строка или null. Даты ISO или null.
- Тексты: `deploy/connect-market/dashboard-brand/locales/*.json`, ключ `connect_market.installments`, 10 языков.

## Зона ответственности
`packages/seller-dashboard-starter/src/connect-market/`: `installments-client.ts`, `register.ts`, новые `down-payments-card.tsx`, `down-payments-rules.ts`, `down-payments-rules.test.ts`; `deploy/connect-market/dashboard-brand/locales/*.json` (только новый раздел `connect_market.down_payments`).

## Шаги
1. `installments-client.ts`: интерфейс `DownPaymentRow` с полями из контекста и метод `downPayments: () => request<{ data: DownPaymentRow[] }>('GET', '/connect/installments/down_payments')`.
2. `down-payments-rules.ts`, чистые функции:
   - `formatKopecks(amount: number, currency: string, locale: string): string` — `Intl.NumberFormat(locale, { style: 'currency', currency, minimumFractionDigits: amount % 100 === 0 ? 0 : 2 })` от `amount / 100`. Деление только для показа;
   - `downPaymentStatus(row, now: number): 'not_received' | 'claimed' | 'overdue' | 'waiting'` — в этом порядке: `state === 'not_received'`; есть `claimed_at`; `expires_at` есть и не позже `now`; иначе `waiting`;
   - `itemsText(items): string` — «Название × 2», через запятую; количество 1 не пишется.
3. `down-payments-card.tsx`, `ConnectMarketDownPaymentsCard({ sellerId })`:
   - `useQuery`, ключ `['connect-market', 'down-payments', sellerId]`, `refetchInterval: 60_000`;
   - данных ещё нет, ошибка без прежних данных или список пуст → `null` (карточки нет);
   - иначе `Card` с заголовком, описанием и списком. В строке: товары, взнос, сумма покупки, статус через `StatusBadge` (`claimed` и `not_received` — `warning`, остальные — `neutral`), срок (`expires_at` через `Intl.DateTimeFormat`, только для `waiting`) и кнопка-ссылка;
   - `url` проверяет готовая `httpsUrl` из `installments-rules.ts`. Есть адрес → ссылка `target="_blank" rel="noopener noreferrer"` с видом `Button` size sm. Нет → строка `no_link`;
   - `query.isError` при показанных прежних данных → строка `stale`;
   - язык для форматов: `i18n.language` из `useTranslation()`.
4. `register.ts`: слот `seller.team.after`, id `connect-market-down-payments`, `position: 90`.
5. Тексты, раздел `connect_market.down_payments`. Русский:
   - `title`: «Ждут первого взноса»; `description`: «Покупатель передаёт взнос вам. Не отправляйте товар, пока не подтвердите получение и заказ не появится в списке заказов.»;
   - `amount`: «Взнос: {{amount}}»; `total`: «Покупка на {{amount}}»; `until`: «Передать до {{date}}»;
   - `status.waiting`: «Ждём покупателя»; `status.claimed`: «Покупатель отметил, что передал»; `status.overdue`: «Срок вышел»; `status.not_received`: «Вы ответили: не получен»;
   - `answer`: «Ответить о взносе»; `no_link`: «Ответить можно в кабинете рассрочки.»; `stale`: «Не удалось обновить список. Показываем последний.»
   Остальные 9 языков: перевод этих же строк с тем же смыслом и теми же `{{…}}`. Слово для рассрочки бери из `connect_market.installments.title` того же файла. Порядок и отступы файлов не менять.

## Тесты — написать
1. `formatKopecks`: 200000 → без копеек, 123450 → с копейками.
2. `downPaymentStatus`: все четыре значения; `not_received` важнее `claimed_at`; `claimed_at` важнее прошедшего срока; `expires_at` null → `waiting`.
3. `itemsText`: одна вещь, количество 2, несколько товаров, пустой список.
4. Во всех 10 файлах языков одинаковый набор ключей `connect_market.down_payments` и одинаковые `{{…}}`.

## ✅ Делать
- [ ] в `packages/seller-dashboard-starter`: `node_modules/.bin/vitest run` → exit 0
- [ ] там же `node_modules/.bin/tsc --noEmit` → exit 0
- [ ] `biome check` из корневого `node_modules/.bin` на изменённых файлах → exit 0

## ❌ Не делать
- [ ] не менять файлы вне зоны: их правят параллельные исполнители
- [ ] не коммитить, не пушить, не ставить пакеты, не обращаться к рабочим серверам: это решает оркестратор
- [ ] не улучшать и не переписывать то, чего нет в шагах: лишнее не пройдёт приёмку
- [ ] не добавлять кнопки «Получен» и «Не получен»: продавец отвечает только на странице рассрочки по ссылке
- [ ] не писать слова «кредит» и «проценты», названия партнёров и настоящие условия: репозиторий открыт, в тестах только вымышленные суммы
- [ ] не запускать `npx biome`: он качает чужую версию

## Стоп-условие
Шаг противоречит коду, нужен файл вне зоны или тест падает не из-за твоей правки: остановись и сообщи.

## Готово, когда
- все команды из «Делать» → exit 0
- `git status --porcelain` показывает только файлы зоны

## Отчёт
Чеклист всех пунктов «Тесты», «Делать», «Не делать» и «Готово, когда» с доказательствами (команда и итоговая строка), изменённые файлы, отклонения, что не сделано. Сжато.
