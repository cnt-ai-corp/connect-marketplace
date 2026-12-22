# ТЗ client-site-1: фундамент сайта
Статус: принято
Исполнитель: haiku

## Цель
Папка `client_site/` собирается, отвечает SSR-заглушками на всех маршрутах и содержит готовые библиотеки данных, фильтра, цен и корзины.

## Контекст
- Контракт модулей, маршруты и цвета: `docs/plans/connect-market-client-site.md`. Сигнатуры копировать дословно.
- Официальный шаблон React Router лежит в `tpl` (рабочая папка сессии).
- Фото лежат в `<ID>.jpg` (рабочая папка сессии).
- SDK зовётся так: `createClient({ baseUrl, publishableKey, locale: 'ru', currency: 'RUB', country: 'RU', fetch })`; списки: `client.products.list({ page, limit: 100, expand: ['variants', 'media', 'categories'] })` и `client.categories.list({ limit: 100 })`, ответ `{ data, meta: { page, pages } }`. Запросы идут на `<baseUrl>/api/v3/store/products` и `/api/v3/store/categories`.

## Зона ответственности
Можно менять: только `client_site/**` и новый файл `.github/workflows/client-site.yml`.

## Шаги
1. Скопировать шаблон в `client_site/`. Удалить `app/welcome`, `public/favicon.ico`, `README.md`.
2. `package.json`: name `movlaev-site`, заменить `"*"` у пакетов react-router на `^<последняя версия из npm view react-router version>`; добавить dependencies `"@spree/sdk": "npm:@cnt-ai/market-sdk@6.0.700"`, `@fontsource-variable/montserrat`, `@fontsource-variable/inter`, `@fontsource-variable/jetbrains-mono`; devDependency `vitest`; скрипт `"test": "vitest run"`. Выполнить `npm install` внутри `client_site` (создаст `package-lock.json`). Если SDK требует `zod` — добавить его.
3. `vitest.config.ts` отдельным файлом: alias `~` → `./app`, environment `node`, include `app/**/*.test.ts`.
4. `app/app.css`: `@import "tailwindcss";`, импорт трёх шрифтов fontsource, блок `@theme` с токенами из RFC: `--color-paper`, `--color-ink`, `--color-muted`, `--color-line`, `--color-card`, `--color-accent`, `--color-warn`, `--font-display` ('Montserrat Variable'), `--font-sans` ('Inter Variable'), `--font-mono` ('JetBrains Mono Variable'). `body`: фон paper, цвет ink. `:focus-visible` — обводка 2px ink с отступом 2px. `@media (prefers-reduced-motion: reduce)` отключает переходы.
5. Фото → `client_site/public/photos/<имя>.webp` командой `cwebp -q 78 -resize 960 0 <in> -o <out>`:
   leather-rail=DK118BUX57, leather-man=EG8XS8DH85, puffer=59PV3K0KF8, denim-jacket=32ZVN7GBO4, blue-suit=OERP9XI9YB, white-suit=1ZSNQTSXVM, check-suit=Y9UAO6CRX3, blazers=UAOOGH6M48, buttons=VKDXQQRLKW, shirt-office=OIYW6T2ZLT, white-tee=Y33U47TZA0, hoodie-blue=EU4KRTXEQH, hoodie-grey=XZCLXHGALF, hoodie-street=03VHGM3VIB, knits=OA0AFM3HYZ, fleece=1CB68CA729, striped=SWRREC0K3A.
   Для `og` дополнительно: `public/og.jpg` 1200x630 из OERP9XI9YB (ffmpeg, scale+crop).
6. `public/favicon.svg`: чёрный квадрат 64x64 с радиусом 14 и белой буквой M, начерченной через `<path>`.
7. `app/lib/types.ts` — типы из RFC дословно.
8. `app/lib/demo-data.server.ts` — массив исходных товаров (название, slug латиницей, категория, цена в рублях целым числом, описание 1–2 предложения, цвет и код цвета, список размеров, фото, `imagePosition`). Категории: `jackets` «Куртки», `suits` «Костюмы и пиджаки», `shirts` «Рубашки», `knit` «Трикотаж и толстовки», `tshirts` «Футболки». 20 товаров: куртки 5, костюмы 5, рубашки 3, трикотаж 5, футболки 2. Бренд в названиях не писать. Цены 1 999–24 999 ₽. Размеры S–2XL, у костюмов 46–56. У 4 товаров сделать один размер недоступным (`in_stock: false`). У 6 товаров — два цвета (варианты = цвета × размеры). Фото брать по смыслу категории; `shirts` — `shirt-office` и `buttons`, `tshirts` — `white-tee`. Фото можно повторять.
9. `app/lib/demo-fetch.server.ts` — `export const demoFetch: typeof fetch`. По пути URL: `/api/v3/store/products` → JSON `{ data, meta: { page: 1, limit: 100, count, pages: 1, from: 1, to: count, in: count, previous: null, next: null } }`, `/api/v3/store/categories` → так же, прочее → 404 с `{ error: { code: 'not_found', message: 'Not found' } }`. Товары и категории в форме Store API: типы взять из `@spree/sdk` (`Product`, `Variant`, `Category`), id вида `prod_demo_1`, `variant_demo_1_1`, `ctg_demo_1`; цена `{ amount: '11999.0', currency: 'RUB' }`; `option_values` варианта: `option_type_name` `size` и `color`, у цвета `color_code`; фото в `media[].large_url` = `/photos/<имя>.webp`. Неполные объекты приводить через `as unknown as Product`.
10. `app/lib/config.server.ts` — `getSiteConfig()` читает `process.env` при каждом вызове: `SITE_URL` (по умолчанию `https://movlaev.ru`, срезать `/` в конце), `OWNER_WHATSAPP` (оставить только цифры), `OWNER_TELEGRAM` (срезать `@` и пробелы; не соответствует `^[A-Za-z0-9_]{5,32}$` → пустая строка).
11. `app/lib/catalog.server.ts` — `getCatalog()`: создать SDK-клиент; если заданы `MARKET_API_URL` и `MARKET_PUBLISHABLE_KEY` — без `fetch`, иначе `baseUrl: 'https://demo.invalid'`, `publishableKey: 'demo'`, `fetch: demoFetch`. Читать все страницы товаров. Если задан `MARKET_SELLER_ID` — оставить товары с этим `seller_id`. Преобразовать в `CatalogProduct`: размер и цвет из `option_values` по `option_type_name` (`size`/`color`), нет значения → `''`; `priceMinor` считать из строки `amount` без float (разобрать целую и дробную части строки). Категория — первая в `product.categories`, не корневая; slug категории — последний сегмент `permalink`. Категории без товаров не отдавать. Кэш в памяти модуля 60 секунд; если обновление упало, а старые данные есть — вернуть старые. `imagePosition` взять из экспортированной карты `photoPositions` по имени файла, иначе `center`.
12. `app/lib/filter.ts`, `app/lib/format.ts` — по контракту. `q` ищет без учёта регистра и «ё/е» по названию, категории и цветам. `size` и `color` вместе должны совпасть в одном варианте в наличии. `popular` — исходный порядок. Размеры в facets по порядку S, M, L, XL, 2XL, 3XL, затем числа по возрастанию.
13. `app/lib/cart.ts` — `useSyncExternalStore`, ключ localStorage `movlaev-cart-v1`, серверный снимок — одна и та же пустая константа, чтение в `try/catch` с проверкой формы каждой строки, событие `storage` обновляет другие вкладки. `add` повторного варианта увеличивает количество. Количество от 1 до 99; `setQuantity(…, 0)` удаляет.
14. `app/routes.ts` со всеми маршрутами и файлы-заглушки: `routes/home.tsx`, `routes/catalog.tsx` (для `/catalog` и `/catalog/:category`, вторая запись с `{ id: 'category' }`), `routes/product.tsx`, `routes/cart.tsx`, `routes/robots.ts`, `routes/sitemap.ts`, `routes/healthz.ts` (рабочий: `ok`, text/plain), `routes/not-found.tsx` (loader бросает `data(null, { status: 404 })`). Заглушка страницы — `export default` с `<h1>`.
15. `app/root.tsx`: `lang="ru"`, без Google Fonts, `links` с `/favicon.svg`, `theme-color` `#f3f4ef`, loader `{ categories, config }`, `Header` из `~/components/header` перед `<main>`, `Footer` из `~/components/footer` после, `BottomNav` из `~/components/bottom-nav`. Три компонента — заглушки с именованным экспортом. `ErrorBoundary`: 404 → «Страница не найдена», иначе «Что-то пошло не так», ссылка «В каталог»; стек не показывать.
16. `Dockerfile` из шаблона плюс в последнем слое `ENV NODE_ENV=production HOST=0.0.0.0 PORT=3000`, `USER node`, `EXPOSE 3000`, `CMD ["./node_modules/.bin/react-router-serve", "./build/server/index.js"]`. `.dockerignore` добавить `.env*`, `.git`. `.gitignore`: `node_modules`, `build`, `.react-router`, `.env*`, `!.env.example`. `.env.example` с пустыми переменными из шагов 10–11 и `SITE_URL=https://movlaev.ru`.
17. `.github/workflows/client-site.yml`: name `Client site`; on push с `paths: ['client_site/**', '.github/workflows/client-site.yml']` и `workflow_dispatch`; `permissions: contents: read, packages: write`; `concurrency` по `github.ref` с `cancel-in-progress: true`; job `check` (setup-node 24 с npm-кэшем по `client_site/package-lock.json`; `npm ci`, `npm run typecheck`, `npm test`, `npm run build` в `client_site`) и независимый от него параллельный job `image` (buildx, login ghcr.io через `GITHUB_TOKEN`, build-push `context: client_site`, tag `ghcr.io/cnt-ai-corp/movlaev-site:sha-<первые 7 символов sha>`, cache gha). Версии actions — как в `.github/workflows/connect-cloud-deploy.yml`.

## Тесты — написать (рядом с модулем, `*.test.ts`)
1. `formatPrice(1199900)` → `11 999 ₽` с U+00A0; `plural` для 1, 2, 5, 11, 21.
2. `filterProducts`: поиск, размер+цвет в одном варианте, недоступный вариант не подходит, обе сортировки.
3. `getCatalog()` без env: 20 товаров, 5 категорий, у каждого товара есть варианты, фото и цена > 0; все slug разные; каждый файл `image` есть в `public`.

## ✅ Делать
- [ ] стиль: 2 пробела, одинарные кавычки, без точек с запятой, до 100 символов — корневой Biome проверяет и эту папку
- [ ] из корня репозитория `npx biome check client_site --write` — если бинарника нет, запустить `npx @biomejs/biome@2.6.6 check client_site --write`
- [ ] импорты внутри `client_site` только из npm и `~/` — папка переносимая

## ❌ Не делать
- [ ] не менять файлы вне зоны — их правят другие
- [ ] не коммитить и не пушить — это делает оркестратор
- [ ] не писать «Spree», чужие бренды и open source в видимом тексте — чужие бренды
- [ ] не придумывать телефоны, адреса, условия доставки, отзывы — это данные клиента
- [ ] не дорабатывать заглушки страниц и компонентов — их делает следующая волна

## Стоп-условие
Шаг невыполним или противоречит контракту — остановиться и сообщить.

## Готово, когда
- в `client_site`: `npm run typecheck`, `npm test`, `npm run build` → exit 0
- `PORT=3111 npm start`: `/healthz` 200, `/` 200, `/nope` 404; сервер после проверки остановить
- `git status --porcelain` показывает только зону ответственности

## Отчёт
Чеклист всех пунктов с доказательством одной строкой, отклонения от ТЗ, путь к worktree. Без дампов файлов.
