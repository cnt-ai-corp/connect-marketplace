# ТЗ installments-5: рассрочка на сайте MOVLAEV
Статус: в работе
Исполнитель: haiku
Зона: только `client_site/**`. API описан в `installments-4-site-api.md`, менять его нельзя.

## Шаги
1. `app/lib/installment.server.ts`: `installmentAvailable()`, `startInstallment(input)`, `installmentStatus(token)` через `defineStoreExtension`, образец `app/lib/order.server.ts`. Доступность через `swr-cache.server.ts`; ошибка или 404 → false. Имя, телефон и адрес в логи не писать.
2. Маршрут `installment` (`app/routes/installment.tsx`): страница с составом корзины, формой (Имя, Телефон, Город и адрес, Комментарий), обязательной отметкой согласия на обработку данных со ссылкой на `/privacy` и кнопкой «Перейти к оформлению». Над кнопкой: «Доставка не входит в сумму, её условия согласует продавец». Корзина в браузере, поэтому отправка через `fetch` на resource-маршрут `installment/start` (POST): те же проверки, что в `app/routes/order.ts` (same-origin, JSON, размер, лимит). Общие функции вынести из `order.ts` в `app/lib/json-request.server.ts` без изменения поведения.
   Токен покупки сервер сайта кладёт в cookie `installment`: `HttpOnly; Secure; SameSite=Lax; Path=/installment; Max-Age=86400`; в адрес, HTML и JSON он не попадает. Ответ `{ redirectUrl }`; перейти `window.location.assign`. Сервер принимает только `https:` адрес, иначе 502. `key` — `crypto.randomUUID()`, хранить в `sessionStorage` вместе с составом корзины; состав изменился → новый.
3. `app/routes/installment-result.tsx`, постоянный путь `/installment/result` (шлюз сверяет адрес точно): SSR-статус по токену из cookie, опрос раз в 5 секунд до 2 минут через resource-маршрут `installment/status`, который тоже читает cookie. Cookie нет или токен неизвестен → «Не нашли оформление в этом браузере. Напишите продавцу». Тексты: ждём подпись; «Договор подписан, оформление завершается»; «Оформлено в рассрочку» с номером заказа (корзина очищается один раз); «Рассрочка не оформлена», ссылка в корзину; «Оформление проверяется, продавец свяжется с вами». На всех кнопки чата WhatsApp и Telegram. Никогда не писать «оплачено». `noindex`, `Cache-Control: no-store`, `Referrer-Policy: no-referrer`.
4. `app/routes/cart.tsx`: кнопка «Купить в рассрочку» над кнопками чатов, только если рассрочка доступна (loader). Кнопки WhatsApp и Telegram не менять.
5. `app/routes/privacy.tsx`, путь `privacy`: простая политика: какие данные (имя, телефон, адрес), зачем (связаться по заказу и доставить), кому передаются (продавец и маркетплейс Connect Market), как попросить удалить (написать продавцу в чат). Реквизитов не выдумывать. Ссылка в подвале, адрес в sitemap.
6. `README.md`: исправить строку «Заказов на сайте нет…» (заказы создаются в маркетплейсе) и описать рассрочку.

7. Тестовый покупатель. Маршрут `installment/preview` (GET, `?code=`): код 20–200 знаков из `[A-Za-z0-9_-]` кладёт в cookie `installment_preview` (`HttpOnly; Secure; SameSite=Lax; Path=/; Max-Age=86400`) и отвечает 303 на `/cart`; иначе 404. `noindex`, `no-store`, `Referrer-Policy: no-referrer`. Есть cookie → сервер сайта добавляет к запросам рассрочки заголовок `X-Connect-Installments-Preview` и НЕ использует общий кэш доступности, иначе кнопку увидят все. Страница корзины с этой cookie отдаётся с `Cache-Control: private, no-store`.

## Тесты
С cookie тестового покупателя запрос идёт мимо общего кэша, и ответ `true` не виден посетителю без cookie. Проверка формы; отказ чужого origin; редирект не на https → 502; недоступность → кнопки нет; каждый статус страницы результата; токена нет в теле и адресе; `key` сохраняется при повторе и меняется с корзиной; `order.test.ts` проходит без изменений.

## Дизайн
Повторить классы и отступы `cart.tsx`: карточки `rounded-3xl bg-card p-6`, кнопки `h-14 rounded-full`. Поля с `label`, `autocomplete` (`name`, `tel`, `street-address`), ошибки под полем через `aria-describedby`.

## Не делать
Не коммитить, не пушить, не менять файлы вне `client_site/`, не писать телефоны и название финансового партнёра.

## Готово, когда
В `client_site`: `npm run typecheck`, `npm test`, `npm run build` → exit 0 (точные имена в `package.json`); Biome на изменённых файлах чистый; `git status --porcelain` только из зоны. Отчёт: чеклист с доказательствами.
