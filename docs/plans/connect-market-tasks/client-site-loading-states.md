# ТЗ: сайт продавца, загрузка без пустых экранов и блок рассрочки в цветах сайта
Статус: в работе
Исполнитель: implementer (haiku)

## Цель
Страница рассрочки никогда не молчит и не крутится бесконечно, место под блок занято заранее, а сам блок выглядит частью сайта.

## Контекст
Папка `client_site/`.
- `app/routes/installment.tsx`: состояния `idle | sending | checking | stuck`. При `programs === null` показана серая плашка высотой `h-96`. При `sending` текста нет.
- `loadPrograms` и `startUntilKnown` из `app/lib/installment-request.ts` имеют свои сроки: 15 с на список, 20 с на одну попытку оформления. Этот файл не менять: его правит другое задание.
- Адрес страницы рассрочки появляется только в ответе на оформление. До него адреса нет, и придумывать его нельзя.
- `app/routes/cart.tsx`, `loader`: ждёт `installmentAvailable(preview)` без своего срока. Пока он ждёт, покупатель не видит корзину.
- Блок `@cnt-ai/connect-installments` задаёт переменные `--cnt-inst-*` прямо на `.cnt-inst-option`, `.cnt-inst-result`, `.cnt-inst-declined`. Значения на `:root` не подействуют. Тема сайта: `--color-ink`, `--color-muted`, `--color-line`, `--color-card` в `app/app.css`.

## Пять правил QR и слабой связи
- Одно действие: прежние вызовы, новой операции нет. MCP не нужен: договор подписывает сам покупатель.
- Ссылка: после ответа сервера показываем обычную ссылку на полученный адрес. QR-код — отдельное задание.
- Связь: хорошая — скелета не видно; слабая — скелет, затем «Соединение медленное»; обрыв — ошибка и «Повторить»; сервер недоступен — остаются WhatsApp и Telegram.
- Повтор: кнопка «Повторить» есть только у чтения. Оформление повторяет прежний код с тем же номером.
- В адресах и журнале нет личных данных.

## Зона ответственности
- `client_site/app/lib/loading-stage.ts` и `loading-stage.test.ts` (новые)
- `client_site/app/components/installment-skeleton.tsx` (новый)
- `client_site/app/routes/installment.tsx`
- `client_site/app/routes/cart.tsx` (только `loader`)
- `client_site/app/app.css`
- новый тест `client_site/app/routes/installment-loading.test.tsx`

## Шаги
1. `loading-stage.ts`: `type Stage = 'quiet' | 'skeleton' | 'slow'`; `stageAt(elapsedMs: number): Stage`: меньше 1000 → `quiet`, меньше 6000 → `skeleton`, иначе `slow`. Хук `useLoadingStage(active: boolean, restartKey: unknown): Stage`: при `active` ставит два таймера (1000 и 6000 мс), при смене `restartKey` или `active` начинает заново, при размонтировании снимает таймеры. При `active === false` возвращает `quiet`.
2. `installment-skeleton.tsx`: принимает `stage` и `onRetry`. Корень с `aria-busy="true"` и постоянной `min-h-96` на всех этапах, чтобы страница не прыгала. `quiet` → пустая плашка. `skeleton` → серые полосы по форме блока (строка заголовка, четыре колонки платежей, строка суммы; у полос `aria-hidden="true"`, класс `animate-pulse motion-reduce:animate-none`) и `<p role="status">Загружаем условия рассрочки…</p>`. `slow` → те же полосы, `<p role="status">Соединение медленное.</p>` и кнопка «Повторить».
3. `installment.tsx`, `programs === null` → `<InstallmentSkeleton>` с этапом от `useLoadingStage(programs === null && !loadFailed, attempt)`. «Повторить» увеличивает `attempt`. Ответ прежнего запроса уже отбрасывается флагом `cancelled`.
4. `installment.tsx`, `phase === 'sending'` → текст `<p role="status">Открываем страницу рассрочки…</p>`. Через 6 с в этом же состоянии → «Соединение медленное. Продолжаем оформление.» Кнопки повтора здесь нет.
5. `installment.tsx`: после исхода `redirect` запомнить адрес в состоянии `openUrl` до `window.location.assign`. Если через 6 с страница ещё открыта, показать `<a href={openUrl}>Перейти к рассрочке</a>`. В обработчике `pageshow` с `persisted` очищать `openUrl`.
6. `cart.tsx`, `loader`: ждать `installmentAvailable` не дольше 1500 мс через `Promise.race`, по сроку считать `false`. Таймер снять в `finally`.
7. `app.css`: правило для `:root .cnt-inst-option, :root .cnt-inst-result, :root .cnt-inst-declined`: `--cnt-inst-text: var(--color-ink)`, `--cnt-inst-text-muted: var(--color-muted)`, `--cnt-inst-bg: var(--color-card)`, `--cnt-inst-border: var(--color-line)`, `--cnt-inst-border-selected: var(--color-ink)`, `--cnt-inst-accent: var(--color-ink)`. Скругления не менять: их даст сам блок в следующей версии.

## Тесты — написать
1. `stageAt`: 0, 999, 1000, 5999, 6000.
2. Список не отвечает: на 1-й секунде виден статус загрузки, на 6-й «Соединение медленное.» и «Повторить». Нажатие делает новый запрос и снова начинает с начала.
3. Быстрый ответ (до 1 с) → текста загрузки не было.
4. Оформление: сразу «Открываем страницу рассрочки…», через 6 с второй текст, кнопки «Повторить» нет, отправка одна.
5. Получен адрес, страница не ушла 6 с → ссылка ведёт ровно на полученный адрес.
6. `pageshow` с `persisted: true` → кнопка оформления активна, ссылки нет.
7. `loader` корзины при зависшем `installmentAvailable` отвечает за 1500 мс с `installment: false`.

## ✅ Делать
- [ ] в `client_site`: `npm run typecheck`, `npx vitest run --maxWorkers=2 --testTimeout=60000`
- [ ] линтер на своих файлах: `node_modules/.bin/biome` из корня основной копии проекта. Не `npx biome`: это другой, посторонний пакет

## ❌ Не делать
- [ ] не менять `installment-request.ts`, `installment-start.ts`, `installment.server.ts`, `installment-key.ts`: их правит другое задание
- [ ] не менять пакет блока и не писать его классы в разметке
- [ ] не придумывать адрес страницы рассрочки
- [ ] не коммитить и не пушить

## Стоп-условие
Шаг противоречит коду или нужен файл вне зоны → остановись и сообщи.

## Готово, когда
- все проверки → exit 0; `git status --porcelain` показывает только файлы зоны

## Отчёт
Чеклист всех пунктов с доказательствами, изменённые файлы, отклонения, что не сделано. Сжато.
