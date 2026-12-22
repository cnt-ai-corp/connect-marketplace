# ТЗ: QR-код рассрочки на market.cnt.me
Статус: в работе
Исполнитель: implementer (haiku)

## Цель
На компьютере покупатель видит QR-код на странице подтверждения, оформляет на телефоне, а страница сама открывает заказ. Пока показ на сервере выключен, витрина ведёт себя как сейчас.

## Контекст
Репозиторий витрины. Пакет `@cnt-ai/connect-installments` 0.2.0 уже установлен. Описание блока: `node_modules/@cnt-ai/connect-installments/README.md`, раздел «QR на сайте»; типы: `dist/types.d.ts` (`InstallmentQrBlockProps`). Стили пакета уже подключены в `layout.tsx`.
- Сессия оплаты хранит в `external_data`: `redirect_url`, `qr_url` (только при включённом показе), `awaiting_customer`.
- `src/lib/data/installments.ts`: `startInstallmentsPayment` создаёт сессию и отдаёт `redirectUrl`.
- `src/lib/data/payment.ts:320-338`: для незавершённой рассрочки `confirmPaymentAndCompleteCart` отдаёт только `status`.
- `(checkout)/confirm-payment/[id]/page.tsx`: опрос уже есть. Ветка `blocked` через 2 минуты заменяет всю страницу, и код пропал бы, пока покупатель подписывает.
- Тексты блока только русские, как у `InstallmentOption`. Поэтому QR показываем при `locale === "ru"`, остальные переходят как сейчас.

## Пять правил QR и слабой связи
- Одно действие: QR и ссылка ведут к одному договору. Инструмента MCP нет: договор подписывает сам покупатель.
- Ссылка и QR: `qr_url` только в QR, `redirect_url` только в ссылку, как есть, одно вместо другого не подставлять.
- Связь: хорошая → заказ открывается сам; слабая → опрос идёт; нет связи у компьютера → QR остаётся, «Нет связи» и «Обновить»; нет связи у обоих → то же, договор ждёт до срока.
- Повтор: перезагрузка показывает тот же договор. Заказ открываем только после `success` от сервера.
- Секретов нет: `qr_url` не попадает в адрес страницы, журнал и хранилище браузера.

## Зона ответственности
- `src/lib/data/installments.ts`, `src/lib/data/payment.ts`
- `src/components/checkout/InstallmentsPaymentForm.tsx`, новый `src/lib/utils/desktop.ts`
- `src/app/[country]/[locale]/(checkout)/confirm-payment/[id]/page.tsx`
- тесты рядом с этими файлами в `__tests__`

## Шаги
1. `payment.ts`: в незавершённый ответ добавь необязательное поле `installment: { qrUrl?: string; pageUrl?: string; awaitingCustomer: boolean }`. Значения из `completeResult.external_data`, адреса только через `isHttpsUrl`. Поле есть, только если есть `qrUrl`. `UNKNOWN_OUTCOME` не менять.
2. `installments.ts`: успешный ответ получает необязательный `waitUrl` = `installmentReturnPath({ country, locale, cartId, sessionId })`, только если `external_data.qr_url` проходит `isHttpsUrl` и `locale === "ru"`. Сам `qr_url` не возвращай.
3. `desktop.ts`: `isDesktop(): boolean` → `window.matchMedia("(hover: hover) and (pointer: fine) and (min-width: 1024px)").matches`. Нет `matchMedia` → `false`.
4. `InstallmentsPaymentForm.tsx`: в `InstallmentsStartResult` добавь `waitUrl?: string`. Если `waitUrl` начинается с `/` и `isDesktop()`, открывай его вместо `redirectUrl` тем же `window.location.assign`; запасная ссылка ведёт туда же. Проверка `isHttpsUrl(redirectUrl)` остаётся.
5. `page.tsx`:
   - состояние `known`: последний ответ с `installment` и его `status`. Ответ `pending` без `installment`, кроме `status === "unknown"`, сбрасывает его в `null`. `unknown` и зависшая проверка `known` не трогают;
   - QR показываем при `locale === "ru"`, `known` не пуст и `known.status === "pending"` либо `awaitingCustomer`. Эта проверка стоит **раньше** ветки `blocked`;
   - `InstallmentQrBlock`: `state` = `"waiting"` при `pending`, иначе `"processing"`; `offline={installmentStatus === "unknown"}`; `qrUrl`, `pageUrl`; `onRefresh` запускает проверку сразу;
   - ручная проверка: функция из эффекта в `useRef`. Если текущая проверка зависла (`stalled`), делает `window.location.reload()`, как `returnToTab`; если просто идёт — ничего; иначе снимает таймер и вызывает `check()`;
   - под блоком, когда автоматические проверки закончились и `offline` нет: время последней проверки и кнопка `t("installmentsRefresh")` с той же ручной проверкой. Для этого заведи состояние `checksEnded`;
   - `cancel` и `onRenew` не передавай: при отмене и истёкшем сроке страница, как сейчас, возвращает к оформлению.

## Тесты — написать
1. `payment`: `external_data` с `qr_url` → поле `installment`; без него или с `http` → поля нет.
2. `startInstallmentsPayment`: `ru` и `qr_url` → `waitUrl`; `en` или нет `qr_url` → нет. `qr_url` в ответе не встречается.
3. Форма: компьютер и `waitUrl` → открыт он; телефон → `redirectUrl`; компьютер без `waitUrl` → `redirectUrl`.
4. Страница: `pending` с `installment` → код (`role="img"`) и ссылка на `pageUrl`; QR-адреса нет ни в одном `href`.
5. Через 3 минуты код на месте. Должен падать, если проверка стоит после `blocked`.
6. `unknown` после показа кода → код остался, «Нет связи», «Обновить» запускает проверку. Зависшая проверка → код остался, «Обновить» перезагружает страницу.
7. После 10 минут → код и кнопка обновления.
8. `success` после кода → открыт заказ. `processing` без `awaitingCustomer` → кода нет.
9. Без `installment` и при `locale="en"` → прежний вид: старые тесты проходят без изменений.

## ✅ Делать
- [ ] `node_modules/.bin/vitest run --maxWorkers=2 --testTimeout=60000` целиком → exit 0 без «Unhandled Errors»
- [ ] `node_modules/.bin/tsc --noEmit`, `node_modules/.bin/biome check .`, проверка ключей `check:locales` из `package.json` → exit 0

## ❌ Не делать
- [ ] не менять файлы вне зоны: их правят параллельные исполнители
- [ ] не коммитить, не пушить, не ставить пакеты, не обращаться к рабочим серверам
- [ ] не улучшать и не переписывать то, чего нет в шагах
- [ ] не запускать `next dev`: он правит `AGENTS.md`
- [ ] не писать адрес QR-кода в журнал, адрес страницы, события и отчёты об ошибках: по нему видно содержимое заказа

## Стоп-условие
Шаг противоречит коду, нужен файл вне зоны или тест падает не из-за твоей правки: остановись и сообщи.

## Готово, когда
- все команды из «Делать» → exit 0
- `git status --porcelain` показывает только файлы зоны

## Отчёт
Чеклист всех пунктов «Тесты», «Делать», «Не делать» и «Готово, когда» с доказательствами (команда и итоговая строка), изменённые файлы, отклонения, что не сделано. Сжато.
