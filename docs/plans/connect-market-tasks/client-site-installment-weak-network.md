# ТЗ: рассрочка на сайте продавца при слабой связи
Статус: в работе
Исполнитель: implementer (haiku)

## Цель
Покупатель на сайте продавца не видит ложных ошибок рассрочки и не остаётся без ответа, когда связь плохая.

## Контекст
- `client_site/app/routes/installment.tsx`, `submit`: ответ 202 тоже `response.ok`, поэтому страница переходит на адрес `undefined`.
- Там же сбой загрузки программ превращается в пустой список, и покупатель читает «Рассрочка сейчас недоступна».
- `client_site/app/lib/installment.server.ts`, `installmentPrograms`: сбой и тайм-аут дают `[]`.
- `client_site/app/routes/installment-result.tsx`: опрос молча кончается через 2 минуты, запрос без тайм-аута.
- `client_site/app/lib/installment-key.ts`: ключ лежит в `sessionStorage`, поэтому новая вкладка открывает второй договор на ту же покупку. При закрытом хранилище каждый вызов даёт новый ключ.
- Лимит сайта на `/installment/start` — 10 запросов в минуту с адреса.
- Тесты: vitest, окружение `node`, только `app/**/*.test.ts`. Библиотеки для рендера React нет и ставить её нельзя, поэтому логика выносится в модули `app/lib`.

## Пять правил QR и слабой связи
- Одно действие: сайт зовёт тот же вызов API, что и раньше. Инструмента MCP нет: договор подписывает сам покупатель.
- Ссылка: адрес договора приходит от сервера. QR на этой странице не показывается.
- Четыре состояния связи: хорошая → переход; слабая → автоповтор; нет связи у покупателя → автоповтор, затем кнопка; нет связи у сервера → то же.
- Повтор безопасен: все повторы идут с тем же `key` и тем же телом.
- Секретов в адресах нет: токен остаётся в cookie.

## Зона ответственности
Можно менять и создавать только:
- `client_site/app/routes/installment.tsx`
- `client_site/app/routes/installment-result.tsx`
- `client_site/app/routes/installment-programs.ts` и `installment-programs.test.ts`
- `client_site/app/lib/installment.server.ts` и `installment.server.test.ts`
- `client_site/app/lib/installment-key.ts` и `installment-key.test.ts`
- новые `client_site/app/lib/installment-request.ts`, `installment-request.test.ts`, `installment-poll.ts`, `installment-poll.test.ts`

Нужен другой файл → стоп, сообщить.

## Шаги
1. `installment.server.ts`: `installmentPrograms` возвращает `Promise<unknown[] | null>`. `null`: сеть, тайм-аут 4 с, 429, 5xx, ответ без массива `data`. `[]`: пустой массив от сервера или ошибка со статусом 400–499, кроме 429.
2. `installment-programs.ts`: при `null` ответ `Response.json({ error: 'unavailable' }, { status: 503, headers: NO-STORE })`, где заголовок тот же `Cache-Control: no-store`. Исправить комментарий над `loader`.
3. `installment-key.ts`: ключ общий для всех вкладок и живёт 30 минут, как открытый договор.
   - Хранилище по умолчанию у `attemptKey` и `forgetAttempt` — `window.localStorage` вместо `window.sessionStorage`.
   - В `Attempt` добавить `at: number`. Сигнатура: `attemptKey(composition, storage = window.localStorage, now = Date.now())`. Сохранённый ключ годится, если `composition` совпадает и `now - at < 30 * 60 * 1000`. Запись без `at` не годится. `at` при повторном использовании не обновлять.
   - Переменная модуля `memory: Attempt | null`: `attemptKey` пишет в неё всегда. Если чтение хранилища бросило исключение, а `memory` годится по тем же правилам, вернуть её ключ. `forgetAttempt` обнуляет `memory`.
   - Обращение к `window.localStorage` может само бросить исключение, когда хранилище закрыто. Поэтому брать его внутри `try`, а не в значении параметра по умолчанию: параметр сделать `storage?: Storage`.
4. `installment-request.ts`:
   - `loadPrograms(items, fetcher = fetch): Promise<ProgramView[] | null>`. POST `/installment/programs`, `signal: AbortSignal.timeout(15_000)`. Не 2xx, исключение или `programs` не массив → `null`. Иначе `toPrograms(...)`.
   - `type StartOutcome = { kind: 'redirect'; url: string } | { kind: 'refused'; status: 400 | 403 | 422 } | { kind: 'unknown' }`.
   - `startOnce(body: string, fetcher = fetch): Promise<StartOutcome>`. POST `/installment/start`, `signal: AbortSignal.timeout(20_000)`. Статус 200 и `httpsUrl(data.redirectUrl)` не `null` (функция есть в `installment-view.ts`) → `redirect`. 400, 403, 422 → `refused`. Всё остальное, включая 202, 429, 5xx, битый JSON и исключение, → `unknown`.
   - `startUntilKnown(body: string, options: { onUnknown: () => void; signal: AbortSignal; fetcher?: typeof fetch }): Promise<StartOutcome>`. Вызывает `startOnce`. После каждого `unknown` вызывает `onUnknown`, ждёт 10 с через `setTimeout` и повторяет с тем же `body`. Новый вызов не начинается, если с начала прошло 120 с или `signal.aborted`. Тогда вернуть `{ kind: 'unknown' }`.
5. `installment.tsx`, программы: состояние `loadFailed: boolean` и счётчик `attempt`. `useEffect` зависит от `[lines, attempt]` и зовёт `loadPrograms`. `null` → `loadFailed = true`. Пока идёт загрузка, в блоке-заглушке показать `<p role="status">Загружаем условия рассрочки…</p>` и убрать у этого блока `aria-hidden`. При `loadFailed` показать секцию как у «Рассрочка сейчас недоступна», но с текстом «Не удалось загрузить условия рассрочки.», кнопкой `type="button"` «Повторить» (сбрасывает `loadFailed`, увеличивает `attempt`, класс `min-h-11`) и ссылкой «В корзину». «Рассрочка сейчас недоступна.» остаётся только для пустого списка.
6. `installment.tsx`, отправка: состояние `phase: 'idle' | 'sending' | 'checking' | 'stuck'` вместо `busy`; `pendingBody = useRef<string | null>(null)`; `controller = useRef<AbortController | null>(null)`.
   - Обычная отправка: проверить поля, собрать тело один раз, сохранить в `pendingBody`, вызвать функцию `run()`.
   - `run()`: `phase = 'sending'`, новый `AbortController`, `startUntilKnown(pendingBody.current, { onUnknown: () => setPhase('checking'), signal })`.
   - `redirect` → `window.location.assign(url)`, `phase` не менять. `refused` → `pendingBody = null`, `phase = 'idle'`, текст из `START_MESSAGES[status] ?? START_FAILED`. `unknown` → `phase = 'stuck'`; если `signal.aborted`, состояние не менять.
   - Пока `phase` не `idle`, поля, флажок согласия и выбор программы недоступны: обернуть форму и список программ в `<fieldset disabled={phase !== 'idle'}>` с классом `contents`.
   - `checking`: `<p role="status">Проверяем оформление. Не закрывайте страницу.</p>`.
   - `stuck`: `<p role="alert">Пока не удалось узнать, создано ли оформление. Проверьте ещё раз: второй договор не появится.</p>` и вне отключённого `fieldset` кнопка `type="button"` «Проверить ещё раз», которая зовёт `run()` с тем же `pendingBody`.
   - Удалить ключи 202, 429 и 503 из `START_MESSAGES`, добавить 403 с текстом `START_FAILED`.
   - `useEffect` при размонтировании зовёт `controller.current?.abort()`. Событие `pageshow` с `event.persisted === true` ставит `phase = 'idle'` и `pendingBody = null`.
7. `installment-poll.ts`:
   - `nextPollDelay(elapsedMs: number): number | null`: меньше 120 000 → 5 000; меньше 600 000 → 15 000; иначе `null`.
   - `type PollAnswer = { kind: 'view'; view: ResultView } | { kind: 'failed' }`; `readStatus(fetcher = fetch): Promise<PollAnswer>`: GET `/installment/status` как сейчас, `AbortSignal.timeout(15_000)`. 404 → `view: null`, 2xx → `view`, остальное и исключение → `failed`.
8. `installment-result.tsx`: опрос через `readStatus` и `nextPollDelay` от времени открытия страницы. Два запроса одновременно не идут (флаг `inFlight`). После каждого ответа `view` записать `lastCheckedAt = new Date()`; при `failed` оставить прошлое состояние и поставить `failed = true`. Возврат на вкладку (`visibilitychange`, `visible`) сразу запускает проверку. Если `active` и (прошло 120 с или `failed`), под карточкой показать «Оформление ещё проверяется.» (при `failed` — «Не удалось обновить статус.»), «Последняя проверка: ЧЧ:ММ», если `lastCheckedAt` есть, и кнопку «Обновить статус» (`min-h-11`), которая запускает проверку. Кнопка работает и после 10 минут. Таймеры и обработчики снимаются при уходе.

## Тесты — написать
1. `installmentPrograms`: 503, обрыв, тайм-аут 4 с, 429 → `null`; 422 и пустой массив → `[]`.
2. Маршрут программ: `null` → 503, `[]` → 200 и пустой список.
3. `attemptKey`: два вызова с одним хранилищем (как две вкладки) дают один ключ; через 30 минут — новый; старая запись без `at` — новый. С хранилищем, которое бросает: два вызова с тем же составом дают один ключ, с другим — другой, после `forgetAttempt` — новый.
4. `startOnce`: 200 с https → `redirect`; 200 с `http:` или без адреса → `unknown`; 202, 429, 502, 503, исключение → `unknown`; 400, 403, 422 → `refused`.
5. `startUntilKnown` на поддельных таймерах: 202, затем 200 → `redirect`, тело обоих запросов одинаковое, пауза 10 с; вечные 503 → `unknown`, не больше 12 вызовов; 422 после 503 → `refused`; `abort` во время паузы → новых вызовов нет.
6. `loadPrograms`: 503, исключение, не массив → `null`; пустой массив → `[]`.
7. `nextPollDelay` на границах 119 999, 120 000, 599 999, 600 000. `readStatus`: 404, 200, 503, исключение.

Каждый тест на исправленное поведение сначала должен упасть на старом коде там, где старый код это позволяет. Для новых модулей это не требуется.

## ✅ Делать
- [ ] тексты дословно из ТЗ — их сверяет приёмка
- [ ] `npm run typecheck` и `npm test` в `client_site` — их же гоняет CI

## ❌ Не делать
- [ ] не менять файлы вне зоны — их правит другой исполнитель
- [ ] не ставить пакеты, не коммитить и не пушить — это решает оркестратор
- [ ] не создавать новый ключ при повторе — появится второй договор
- [ ] не показывать номера программ, комиссии и названия партнёра — это запрещено договором
- [ ] не рефакторить то, чего нет в шагах

## Стоп-условие
Шаг противоречит коду или нужен файл вне зоны → остановись и сообщи.

## Готово, когда
- `npm run typecheck` → exit 0; `npm test` → 0 failed
- `git status --porcelain` показывает только файлы зоны

## Отчёт
Чеклист всех пунктов с доказательствами, изменённые файлы, отклонения, что не сделано. Сжато.
