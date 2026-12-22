# ТЗ client-site-2a: главная, каталог, карточка
Статус: принято
Исполнитель: haiku

## Цель
Главная и каталог рендерятся на сервере с товарами, фильтрами и SEO-данными.

## Контекст
Контракт и токены: `docs/plans/connect-market-client-site.md`. Библиотеки уже готовы в `client_site/app/lib`. Образцы вида: `1.png` (рабочая папка сессии) (телефон, каталог), `t1.jpg` (рабочая папка сессии) (кадры видео: главная и каталог на компьютере). Повторяем раскладку, но не логотип, тексты и фото.

## Зона ответственности
Можно менять: `client_site/app/routes/home.tsx`, `client_site/app/routes/catalog.tsx`, новые `client_site/app/components/product-card.tsx`, `category-hero.tsx`, `filters.tsx`.

## Шаги
1. `product-card.tsx`: `ProductCard({ product, priority = false })`. Весь блок — `<Link to="/product/slug" prefetch="intent">`. Фото 3:4, радиус 20px, `object-cover`, `object-position` из `imagePosition`, `width=600 height=800`, `alt`=название, `loading` lazy (eager и `fetchPriority="high"` при `priority`), при наведении масштаб 1.03 за 300 мс. Внизу слева на фото плашка «Фото для примера» (mono, 10px, белый фон 85%, pill). Под фото: цена жирным 17px, строка `MOVLAEV` mono 11px muted, название 14–15px. Нет в наличии → подпись «Нет в наличии» цветом warn.
2. `category-hero.tsx`: `CategoryHero({ title, count, image, position })`. Блок с фото, радиус 24/32px, высота 220px телефон и 380px от `lg`, тёмный градиент снизу слева, плашка «N товаров в наличии» (mono, формы через `plural`), `<h1>` Montserrat 600 белым, `clamp(2.25rem, 7vw, 6.5rem)`, межстрочный 0.95, `overflow-wrap: anywhere`, после названия точка с прозрачностью 0.45 (`aria-hidden`).
3. `filters.tsx`: `Filters({ sizes, colors, query })`. Обычная `<Form method="get" preventScrollReset>`, при `onChange` формы — `submit(form, { replace: true, preventScrollReset: true })` через `useSubmit`; в `<noscript>` кнопка «Показать». Скрытое поле `q`, если есть поиск. Сортировка `<select name="sort">`: «Популярные», «Сначала дешевле», «Сначала дороже». Размеры — чекбоксы `name="size"` в виде плиток, выбранная чёрная; цвета — чекбоксы `name="color"` с кружком цвета. Чекбоксы скрыты классом `sr-only`, фокус виден на плитке через `peer-focus-visible`. На телефоне размеры и цвета лежат в `<details>` с подписью «Фильтры» и числом выбранных; от `lg` это левая колонка 260px, раскрытая всегда. Ссылка «Сбросить», если что-то выбрано. Форме дать `key` из строки запроса, чтобы кнопка «Назад» обновляла поля.
4. `catalog.tsx`: loader читает `getCatalog()`, `params.category`, `parseQuery`. Неизвестная категория → `throw data(null, { status: 404 })`. Вернуть `{ products, category, categories, total, sizes, colors, query, siteUrl }`; `sizes` и `colors` считать до фильтра. Страница: хлебные крошки (mono), `CategoryHero` (для `/catalog` заголовок «Каталог», при поиске «Поиск: …», фото `/photos/leather-rail.webp`), ряд категорий-пилюль с горизонтальной прокруткой (текущая чёрная, `aria-current="page"`; первая — «Все»), затем `Filters` и сетка: 2 колонки, `md` 3, `xl` 4. Первым четырём карточкам `priority`. Пусто → «Ничего не нашлось» и ссылка на сброс.
5. `catalog.tsx` meta через `pageMeta`: canonical всегда без параметров; `noindex`, если есть `q`, `size`, `color` или `sort`; JSON-LD крошек. Заголовок: «Куртки — купить мужскую одежду | MOVLAEV».
6. `home.tsx`: loader отдаёт категории и по 5 первых товаров каждой. Первый экран: слева `<h1>` «Добро пожаловать <span muted>в MOVLAEV</span>», строка «Мужская одежда. Выберите вещи и отправьте заказ в WhatsApp или Telegram.», кнопки «Каталог →» (чёрная) и «Как заказать» (белая, ссылка `#order`); справа три перекрывающихся фото категорий-ссылок с подписью (на телефоне — центральное фото и края соседних). Затем секция на каждую категорию: `<h2>` с точкой, ссылка «Все N →», ряд карточек с горизонтальной прокруткой и scroll-snap на телефоне, сетка 5 колонок от `lg`. В конце секция `id="order"` «Как заказать»: три шага — «Выберите размер и цвет», «Добавьте вещи в корзину», «Отправьте список в WhatsApp или Telegram».
7. `home.tsx` meta через `pageMeta`: title «MOVLAEV — мужская одежда», JSON-LD `WebSite` с `SearchAction` на `/catalog?q={search_term_string}`.

## Тесты — написать
Новых модулей с логикой нет; существующие тесты должны проходить.

## ✅ Делать
- [ ] `npm ci` в `client_site` перед началом — в worktree нет зависимостей
- [ ] из корня репозитория `npx @biomejs/biome@2.6.6 check --write` на своих файлах — CI проверяет стиль
- [ ] цены только через `formatPrice` — единый формат

## ❌ Не делать
- [ ] не менять `app/lib`, `root.tsx`, `routes.ts`, `app.css`, `package.json` — их читают параллельные исполнители
- [ ] не коммитить и не пушить — это делает оркестратор
- [ ] не писать «Spree» и чужие бренды в тексте, не придумывать адреса, скидки, отзывы, сроки — данных клиента нет
- [ ] не добавлять избранное, вход, бонусы, город — этого нет в MVP

## Стоп-условие
Нужен файл вне зоны или контракт не сходится с кодом — остановиться и сообщить.

## Готово, когда
- `npm run typecheck`, `npm test`, `npm run build` → exit 0
- HTML `/`, `/catalog`, `/catalog/knit?size=L` содержит названия товаров; `/catalog/nope` → 404
- `git status --porcelain` показывает только файлы зоны

## Отчёт
Чеклист всех пунктов с доказательством одной строкой, отклонения, путь worktree. Без дампов файлов.
