# ТЗ client-site-3: доводка вида
Статус: принято
Исполнитель: haiku

## Цель
Исправлены огрехи вида, найденные при просмотре на 1440 и 390 px.

## Зона ответственности
Можно менять: `client_site/app/routes/product.tsx`, `routes/cart.tsx`, `routes/home.tsx`, `routes/catalog.tsx`, `client_site/app/components/header.tsx`, `footer.tsx`, `client_site/app/lib/demo-data.server.ts` (только `photoPositions`).

## Шаги
1. `product.tsx`: от `lg` сетка `grid-cols-[minmax(0,1.1fr)_minmax(0,1fr)]`, промежуток 48px. Фото занимает всю левую колонку (убрать у фото и его обёртки ограничение ширины около 55%), 3:4, `max-h-[calc(100vh-160px)]`, `w-full object-cover`. Сейчас на 1440 px фото шириной 358 px, нужно не меньше 600.
2. `photoPositions`: `hoodie-blue` → `3% center`, `fleece` → `74% center`, `hoodie-street` → `45% center`.
3. `home.tsx`: у третьей (правой) карточки первого экрана подпись прижать к правому нижнему углу (`right`, не `left`), чтобы средняя карточка её не закрывала.
4. `home.tsx`: в `<h2>` секций убрать красную точку перед словом; после названия поставить `<span aria-hidden="true" className="opacity-45">.</span>`, как в `category-hero.tsx`.
5. `cart.tsx`: у `aside` `md:top-6` → `md:top-32`; под шапку сейчас уходит верх блока.
6. Ширина и боковые отступы содержимого одинаковы в `header.tsx`, `footer.tsx`, `home.tsx`, `catalog.tsx`, `product.tsx`, `cart.tsx`: `mx-auto max-w-[1280px] px-4 lg:px-8`. Левый край логотипа, заголовков и сеток на 1440 px совпадает.

## Готово, когда
- в `client_site`: `npm run typecheck`, `npm test`, `npm run build` → exit 0
- `npx @biomejs/biome@2.6.6 check client_site` из корня → без ошибок
- `git status --porcelain` показывает только файлы зоны

## ❌ Не делать
- [ ] не менять другие файлы, логику, тексты и метаданные — они приняты
- [ ] не коммитить и не пушить — это делает оркестратор

## Стоп-условие
Шаг противоречит коду — остановиться и сообщить.

## Отчёт
Чеклист шагов и проверок с доказательством одной строкой, отклонения, путь worktree.
