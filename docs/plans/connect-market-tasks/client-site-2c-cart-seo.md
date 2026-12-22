# ТЗ client-site-2c: корзина, отправка в мессенджер, robots и sitemap
Статус: принято
Исполнитель: haiku

## Цель
Из корзины одним нажатием открывается чат владельца в WhatsApp или Telegram с готовым текстом заказа; поисковики получают robots и sitemap.

## Контекст
Контракт и токены: `docs/plans/connect-market-client-site.md`. Библиотеки готовы в `client_site/app/lib`. Образец корзины: `3.png` (рабочая папка сессии) (без бонусов и входа).

## Зона ответственности
Можно менять: `client_site/app/routes/cart.tsx`, `robots.ts`, `sitemap.ts`, новые `client_site/app/lib/order-message.ts`, `order-message.test.ts`, `client_site/README.md`.

## Шаги
1. `order-message.ts`, `buildOrderMessage(lines, siteUrl)` возвращает ровно такой текст (строки «Размер» и «Цвет» пропускаются, если значение пустое):
   ```
   Здравствуйте! Хочу заказать:

   1. Свитшот серый
   Размер L, цвет Серый
   2 шт. × 2 699 ₽ = 5 398 ₽
   https://movlaev.ru/product/svitshot-seryi

   Итого: 2 товара на 5 398 ₽
   ```
   «Товара» — число штук, форма через `plural`.
2. `whatsappLink(message, phone)`: `https://wa.me/<phone>?text=<encodeURIComponent>`; пустой `phone` → `https://wa.me/?text=…`.
3. `telegramLink(message, username, siteUrl)`: есть username → `https://t.me/<username>?text=…`; пустой → `https://t.me/share/url?url=<encodeURIComponent(siteUrl)>&text=…`.
4. `cart.tsx`: `useCart()`, `config` из `useRouteLoaderData('root')`. Строка: фото 96x128 радиус 16, название-ссылка, «Размер L · Чёрный», «Удалить», сумма строки, кнопки − / количество / + по 44px с `aria-label`. Блок «Ваш заказ» (card, радиус 24): «Товары (N)», «Итого», ссылки «Отправить в WhatsApp» (фон `#1f8f4e`, белый текст) и «Отправить в Telegram» (фон `#1f7fb8`, белый текст), обе — `<a target="_blank" rel="noopener noreferrer">`, иконки SVG, высота 56px, pill. Под ними: «Откроется чат с готовым списком. Продавец ответит и подтвердит наличие и цену.»
5. На компьютере две колонки: строки и `sticky` блок 400px. На телефоне одна колонка, блок после строк.
6. Пустая корзина: «В корзине пока пусто» и кнопка «В каталог». Корзина после отправки не очищается: мы не знаем, отправлено ли сообщение. Рядом с заголовком кнопка «Очистить» без диалога.
7. До гидратации сервер отдаёт пустой список, поэтому до монтирования показывать нейтральный блок-заглушку, а не «пусто» (`useSyncExternalStore` с серверным снимком `false`, клиентским `true`).
8. meta корзины: `pageMeta` с `noindex: true`, title «Корзина | MOVLAEV».
9. `robots.ts`: text/plain, `User-agent: *`, `Disallow: /cart`, `Allow: /`, `Sitemap: <siteUrl>/sitemap.xml`, `Cache-Control: public, max-age=3600`.
10. `sitemap.ts`: `application/xml`, `/`, `/catalog`, все категории и товары, адреса абсолютные и экранированные для XML, тот же `Cache-Control`.
11. `README.md` на русском, простыми короткими предложениями: что это; запуск (`npm install`, `npm run dev`); таблица переменных (`SITE_URL`, `OWNER_WHATSAPP`, `OWNER_TELEGRAM`, `MARKET_API_URL`, `MARKET_PUBLISHABLE_KEY`, `MARKET_SELLER_ID`); как заменить тестовые товары настоящими (задать два ключа API); сборка и запуск Docker; что папку можно вынести в отдельный репозиторий; что фото — CC0 со StockSnap.

## Тесты — написать (`order-message.test.ts`)
1. Текст из шага 1 целиком для одной строки с количеством 2.
2. Две строки, вторая без размера и цвета: нумерация и общий итог верны.
3. Ссылки: WhatsApp с номером и без, Telegram с username и без; `new URL(link).searchParams.get('text')` равен исходному сообщению, в том числе с `&`, `#`, `+` в названии.

## ✅ Делать
- [ ] `npm ci` в `client_site` перед началом — в worktree нет зависимостей
- [ ] из корня репозитория `npx @biomejs/biome@2.6.6 check --write` на своих `.ts`/`.tsx` — CI проверяет стиль
- [ ] цены только через `formatPrice` — единый формат

## ❌ Не делать
- [ ] не менять другие файлы `app/lib`, `root.tsx`, `routes.ts`, `app.css`, `package.json` — их читают параллельные исполнители
- [ ] не коммитить и не пушить — это делает оркестратор
- [ ] не использовать `navigator.share` и `window.open` — первый не открывает чат владельца, второй блокируют браузеры
- [ ] не вписывать номера и имена пользователей, даже как пример реального вида — репозиторий публичный
- [ ] не писать «Spree» и чужие бренды — чужие бренды

## Стоп-условие
Нужен файл вне зоны или контракт не сходится с кодом — остановиться и сообщить.

## Готово, когда
- `npm run typecheck`, `npm test`, `npm run build` → exit 0
- `/robots.txt`, `/sitemap.xml` → 200 с верным типом; в sitemap 27 адресов (2 + 5 + 20)
- `git status --porcelain` показывает только файлы зоны

## Отчёт
Чеклист всех пунктов с доказательством одной строкой, отклонения, путь worktree. Без дампов файлов.
