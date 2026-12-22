# ТЗ: QR-код рассрочки на сайте продавца
Статус: в работе
Исполнитель: implementer (haiku)

## Цель
На компьютере покупатель видит QR-код, оформляет на телефоне, а страница сама показывает итог. Пока показ на сервере выключен, сайт ведёт себя как сейчас.

## Контекст
Папка `client_site`, дальше пути от неё. Пакет `@cnt-ai/connect-installments` 0.2.0 уже установлен. Описание блока: `node_modules/@cnt-ai/connect-installments/README.md`, раздел «QR на сайте»; типы: `dist/types.d.ts` (`InstallmentQrBlockProps`).
- Сервер отдаёт `qr_url` в ответе на старт и в статусе. `null` значит «QR не показывать».
- `app/lib/installment.server.ts`: `stateFrom` намеренно не пропускает `qr_url`, это закрепляет тест «never answers a QR link» в `app/routes/installment-status.test.ts`. **Для ответа статуса правило меняется:** `qr_url` нужен странице, чтобы нарисовать код.
- `app/routes/installment-result.tsx`: страница ожидания, опрос уже есть.
- `app/routes/installment.tsx`: после старта открывает страницу рассрочки.
- Сервер также отдаёт `returned: true` при `status: completed`, когда товар возвращён.

## Пять правил QR и слабой связи
- Одно действие: QR, ссылка и кнопка ведут к одному договору. Инструмента MCP нет: договор подписывает сам покупатель.
- Ссылка и QR: `qr_url` только в QR, `continue_url` только в ссылку, как есть, одно вместо другого не подставлять.
- Связь: хорошая → итог появляется сам; слабая → опрос идёт; нет связи у компьютера → QR остаётся, «Нет связи» и «Обновить»; нет связи у обоих → то же, договор ждёт до срока.
- Повтор: перезагрузка показывает тот же договор. «Готово» только при `completed` от сервера.
- Секретов нет: `qr_url` не попадает в адрес страницы, журнал и хранилище браузера.

## Зона ответственности
- `app/lib/installment.server.ts`, `app/lib/installment-request.ts`, `app/lib/installment-copy.ts`, новый `app/lib/desktop.ts`
- `app/routes/installment.tsx`, `app/routes/installment-result.tsx`, `app/routes/installment-start.ts`
- основной файл стилей в `app/` (только одна переменная)
- тесты рядом с этими файлами и `app/routes/installment-status.test.ts`

## Шаги
1. `installment.server.ts`: в `InstallmentState` и `stateFrom` добавь `qr_url?: string | null` и `returned?: boolean`. Комментарий над `stateFrom` исправь. В `StartResponse` добавь `qr_url?: string | null`, в `StartResult` вида `started` — `qr: boolean`: `true`, только если `qr_url` проходит `isSecureUrl`.
2. `installment-start.ts`: в ответ браузеру рядом с `redirectUrl` добавь `qr: true`, только когда `qr` верно. Сам `qr_url` сюда не отдавай. Для уже оплаченного договора поведение прежнее.
3. `desktop.ts`: `isDesktop(): boolean` → `window.matchMedia('(hover: hover) and (pointer: fine) and (min-width: 1024px)').matches`. Нет `matchMedia` → `false`.
4. `installment-request.ts`: исход `redirect` получает `qr: boolean` (`data.qr === true`).
5. `installment.tsx`: если `outcome.qr && isDesktop()`, открывай `/installment/result` вместо внешнего адреса, тем же способом перехода. Иначе как сейчас.
6. `installment-result.tsx`: если `httpsUrl(view.qr_url)` есть и состояние `waiting` либо `finishing` с `awaiting_customer === true`, покажи `InstallmentQrBlock` вместо прежнего блока этих состояний:
   - `state`: `waiting` → `"waiting"`, иначе `"processing"`;
   - `offline={failed}`, `qrUrl`, `pageUrl={httpsUrl(view.continue_url) ?? undefined}`, `onRefresh={() => checkNow.current()}`;
   - скрытый заголовок `<h1 className="sr-only">Рассрочка</h1>`, как у соседних блоков;
   - `cancel` и `onRenew` не передавай: для истёкшего срока уже есть своя карточка с «Создать заново».
7. Нижний раздел «Не удалось обновить статус» при показанном QR: при `failed` не выводи (кнопка есть в блоке); при `slow` без `failed` выведи только время последней проверки и «Обновить статус», без фразы «Оформление ещё проверяется».
8. `returned === true` при `completed`: `ResultCard` с заголовком «Возврат оформлен» и текстом «Номер заказа: N. Уплаченное вам возвращает партнёр рассрочки.»; без номера только вторая фраза. Проверка идёт раньше показа графика.
9. Стили: `--cnt-inst-radius: 16px` в `:root`.

## Тесты — написать
1. Старт: `qr_url` https → `qr: true`, самого адреса в ответе нет; `null`, отсутствует или `http` → поля `qr` нет.
2. Компьютер и `qr` → `/installment/result`. Телефон и `qr` → внешний адрес. Компьютер без `qr` → внешний адрес.
3. Статус отдаёт `qr_url`; тест «never answers a QR link» замени. Токена в ответе по-прежнему нет.
4. Страница: `waiting` с `qr_url` → код (`role="img"`) и ссылка на `continue_url`; QR-адреса нет ни в одном `href`.
5. Запрос статуса не прошёл → код остался, видно «Нет связи», «Обновить» запускает проверку.
6. Прошло больше 2 минут → код на месте, есть «Обновить статус».
7. `completed` после опроса → кода нет, виден итог. `finishing` без `awaiting_customer` → кода нет.
8. Без `qr_url` → разметка `waiting` и `finishing` прежняя: старые тесты проходят без изменений.
9. `returned` → «Возврат оформлен».

## ✅ Делать
- [ ] `node_modules/.bin/vitest run --maxWorkers=2 --testTimeout=60000` целиком → exit 0
- [ ] проверка типов и линтер командами из `package.json` → exit 0

## ❌ Не делать
- [ ] не менять файлы вне зоны: их правят параллельные исполнители
- [ ] не коммитить, не пушить, не ставить пакеты, не обращаться к рабочим серверам
- [ ] не улучшать и не переписывать то, чего нет в шагах
- [ ] не писать адрес QR-кода в журнал, адрес страницы, события и отчёты об ошибках: по нему видно содержимое заказа

## Стоп-условие
Шаг противоречит коду, нужен файл вне зоны или тест падает не из-за твоей правки: остановись и сообщи.

## Готово, когда
- все команды из «Делать» → exit 0
- `git status --porcelain` показывает только файлы зоны

## Отчёт
Чеклист всех пунктов «Тесты», «Делать», «Не делать» и «Готово, когда» с доказательствами (команда и итоговая строка), изменённые файлы, отклонения, что не сделано. Сжато.
