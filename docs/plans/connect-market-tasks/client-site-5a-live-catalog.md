# ТЗ client-site-5a: сайт читает каталог продавца из маркетплейса
Статус: принято
Исполнитель: haiku

## Цель
Сайт показывает товары продавца MOVLAEV из Connect Market; всё, что продавец меняет в панели или через MCP, видно на сайте не позже чем через минуту.

## Контекст
- `client_site/app/lib/catalog.server.ts` уже ходит через SDK. Фильтр продавца в Store API: `seller_id_eq` (ransack, принимает id вида `sel_…`), в SDK это параметр `client.products.list({ seller_id_eq: … })`. Тип принимает имя — передать прямо; не принимает — `q: { seller_id_eq: … }`.
- Продавец не назначает категорию сам, её даёт тип товара. Товар без типа приходит без категории. Сейчас сайт такие товары теряет.
- Сайт читает свой канал: ключ привязан к нему. Контракт — `docs/plans/connect-market-seller-sites.md`. Раздел сайта — дочерняя категория корня; корень (`is_root`) на сайте не показывается.
- Store API отдаёт у товара и категории `meta_title`, `meta_description` (строка или null), у категории ещё `description`.
- У `Media` есть `alt`, `focal_point_x`, `focal_point_y` (число или null).

## Зона ответственности
Можно менять: `client_site/app/lib/catalog.server.ts`, `catalog.test.ts`, `demo-fetch.server.ts`, `types.ts`, `client_site/app/components/product-card.tsx`, `client_site/app/routes/{product,home,catalog,cart}.tsx`, `client_site/app/routes/sitemap.ts`, `client_site/app/root.tsx`, `client_site/app/components/{header,footer}.tsx`, `client_site/app/lib/{seo,config.server}.ts`, `client_site/app/lib/config.test.ts`; создать `client_site/app/lib/site.server.ts`, `client_site/app/lib/site.server.test.ts`; чинить тестовые объекты в `filter.test.ts` и `seo.test.ts`, если типы требуют нового поля.

## Шаги
1. `types.ts`: в `CatalogProduct` добавить `samplePhoto: boolean`.
2. `catalog.server.ts`, выбор режима: заданы все три переменные `MARKET_API_URL`, `MARKET_PUBLISHABLE_KEY`, `MARKET_SELLER_ID` → живой режим; не задана ни одна → демо; задана только часть → `throw new Error('Set MARKET_API_URL, MARKET_PUBLISHABLE_KEY and MARKET_SELLER_ID together')`.
3. Живой режим: передать `seller_id_eq` в `products.list`. Проверку `product.seller_id === sellerId` в памяти оставить: чужой товар на сайт клиента попасть не должен.
4. Категория товара — первая с `is_root` ложно. Нет такой → `categorySlug: ''`, `categoryName: ''`; товар не терять: он виден в «Все», в поиске и на своей странице.
5. Категории каталога — все не корневые, где есть товары, в порядке ответа API.
6. `samplePhoto` = `alt` главного фото равен `Фото для примера`. Главное фото — `primary_media`, иначе `media[0]`. В `demo-fetch` поставить всем фото такой `alt`.
7. `imagePosition`: если у главного фото заданы оба `focal_point_x` и `focal_point_y` — `"<x>% <y>%"`. Значения в API лежат в диапазоне 0–1: умножить на 100 и округлить. Проверить диапазон в `spree/core/app/models/spree/media.rb` (искать `focal_point`); другой диапазон → считать по нему и написать в отчёте. Нет значений → прежняя карта по имени файла, затем `center`.
8. `product-card.tsx`: плашка «Фото для примера» только при `samplePhoto`. `product.tsx`: строка «Фото для примера: …» только при `samplePhoto`; на компьютере и телефоне при нескольких `images` под главным фото ряд миниатюр-кнопок 64x80 (`aria-label="Фото N"`, выбранная с рамкой ink), нажатие меняет главное фото. Одно фото → ряда нет.
9. `product.tsx`: крошка и ссылка категории не выводятся, если `categorySlug` пустой; то же в JSON-LD крошек.

10. SEO: `metaTitle`, `metaDescription` в `CatalogProduct` и `CatalogCategory` (строка или null). Заданы → они в title и description страницы, иначе прежний сгенерированный текст. Описание категории (`description`) вывести абзацем под заголовком категории, если оно есть.
11. Адреса картинок: относительный адрес дополняется `siteUrl`, абсолютный (`https://…`) остаётся как есть — в `og:image`, JSON-LD и sitemap. В sitemap у товара добавить `<image:image><image:loc>` для каждого фото (пространство имён `http://www.google.com/schemas/sitemap-image/1.1`), XML экранировать.
12. `site.server.ts`: `getSite()` — настройки сайта из `GET /connect/site` через `defineStoreExtension('site', …)` из `@spree/sdk`, в демо `{}`; кэш 60 секунд и устаревший ответ при сбое, как в `catalog.server.ts`; 404 или ошибка без кэша → `{}` и запись в журнал, страница не падает.
13. Применить настройки: `whatsapp`/`telegram` из `getSite()` важнее переменных `OWNER_*` (переменные — запасной вариант, та же проверка формата). Кнопки корзины при заданном номере всегда ведут в чат владельца, а не в выбор контакта. `title`, `description` — title и description главной; `hero_title`, `hero_text` — первый экран; `announcement` — строка над шапкой, если не пустая; `address`, `working_hours`, `instagram` — в подвале, если заданы. Нет значения → вид как сейчас.

## Тесты — написать (`catalog.test.ts`, `fetch` подменить через `vi.stubGlobal`, модуль загружать заново через `vi.resetModules()`)
1. Живой режим: запрос товаров содержит `q[seller_id_eq]=sel_test`; товар с другим `seller_id` отброшен.
2. Товар без категорий остаётся в каталоге с `categorySlug === ''`.
3. Задана только часть переменных → ошибка.
4. `samplePhoto` истинно при нужном `alt` и ложно при другом; `focal_point` превращается в проценты.
5. `meta_title` из API попадает в title; без него — прежний текст.
6. Абсолютный адрес фото не получает `siteUrl` спереди.
7. Товар, пропавший из ответа API, после истечения кэша исчезает из каталога и sitemap (`vi.useFakeTimers`).
8. `getSite()`: номер из настроек важнее `OWNER_WHATSAPP`; при 404 берётся переменная.
Переменные окружения после тестов восстановить.

## ❌ Не делать
- [ ] не менять файлы вне зоны (серверный Ruby-код правят параллельные исполнители)
- [ ] не коммитить, не пушить, не обращаться к боевому API

## Готово, когда
- `npm run typecheck`, `npm test`, `npm run build` → exit 0; из корня `npx @biomejs/biome@2.6.6 check client_site` → без ошибок
- `git status --porcelain` показывает только файлы зоны

## Отчёт
Чеклист шагов и проверок с доказательством одной строкой, отклонения, путь worktree.
