# ТЗ client-site-5b: скрипт, который заводит продавца MOVLAEV с тестовыми товарами
Статус: принято
Исполнитель: haiku

## Цель
Скрипт для `bin/rails runner`, который в одной транзакции создаёт в Connect Market продавца, его сайт с разделами, тип товара, опции и 20 тестовых товаров, и который можно безопасно запустить повторно.

## Контекст
- Исходные товары: `client_site/app/lib/demo-data.server.ts` (и `photoPositions`).
- Продавец создаётся через `Spree.seller_create_workflow.call(store:, attributes:)`, допускается через `Spree::Sellers::Approve` с `override_requirements: true` (`spree/core/app/workflows/spree/sellers/`). Пример: `spree/core/lib/tasks/seller_sample_data.rake`.
- Товар продавца выходит в продажу через `Spree.product_propose_workflow` (`spree/core/app/workflows/spree/products/`).
- Сайт и разделы: `ConnectMarket::SellerSites::Provision` и `SaveSection`, контракт в `docs/plans/connect-market-seller-sites.md`; их пишет параллельный исполнитель. Товар продавца с сайтом после `propose` сам публикуется на канале сайта и одобряется.
- Продавец на бою один, маркетплейс пустой: 0 товаров, 0 категорий, 0 опций. Валюта RUB, язык ru.

## Зона ответственности
Можно создать: `deploy/connect-market/server/script/seed_movlaev.rb`, `deploy/connect-market/server/script/seed_movlaev.json`.

## Шаги
1. Изучить (только чтение), как создавать запись каждого вида: `spree/core/app/models/spree/{product,variant,option_type,option_value,product_type,category,media,stock_level,price}.rb`, `spree/core/app/workflows/spree/products/create.rb`, фабрики `spree/core/lib/spree/testing_support/factories/`. Не угадывать имена полей: каждое проверить в схеме или модели.
2. `seed_movlaev.json`: товары из демо-данных — `name`, `slug`, `description`, `type` (название категории), `price` (строка `"11999.00"`), `sizes`, `colors` (`name`, `code`), `unavailable_sizes`, `photo` (имя файла без расширения), `focal` (`[x, y]` в формате модели Media; `3% center` → 0.03, 0.5; `center` → 0.5, 0.5).
3. `seed_movlaev.rb`: вход — `ENV['PHOTOS_BASE_URL']` (адрес, где лежат `/photos/<имя>.webp`), `ENV['SEED_JSON']` (путь к JSON), `ENV['APPLY']`. Без `APPLY=1` всё выполняется и откатывается (`raise ActiveRecord::Rollback`), фото не скачиваются и не прикладываются.
4. Порядок в одной транзакции, каждая запись по «найти или создать»: 
   - опции `size` («Размер») и `color` («Цвет», вид с цветными кружками, если модель его имеет). Кроме значений из товаров добавить размеры XS, S, M, L, XL, XXL, 3XL, 4XL, 46–60 (чётные), 39–45 (обувь), ONE SIZE и цвета чёрный, белый, серый, тёмно-серый, бежевый, коричневый, синий, тёмно-синий, голубой, зелёный, хаки, красный, бордовый, жёлтый, оранжевый, розовый, фиолетовый; `name` латиницей, подпись по-русски, у цвета код. Одинаковые не дублировать;
   - тип товара «Одежда» с опциями size и color;
   - продавец `MOVLAEV`, slug `movlaev`, статус через workflow; сайт `Provision.call(seller:, domain: 'movlaev.ru', code: 'movlaev')`, настройка `title` «MOVLAEV — мужская одежда»; пять разделов через `SaveSection` с адресами `jackets`, `suits`, `shirts`, `knit`, `tshirts`; публикуемый ключ `MOVLAEV site`, привязанный к каналу сайта (`Spree::ApiKey`, `key_type: 'publishable'`);
   - товары с `seller`, типом, ценой в RUB, вариантами (цвета × размеры), SKU вида `MVL-001-GREY-L`, остатком 5 на складе продавца, 0 и без предзаказа для недоступных размеров; в описание ничего не добавлять;
   - раздел товара (`product.categories`) и `Spree.product_propose_workflow`; после него статус `active`, иначе ошибка.
   Товар с таким slug уже есть у этого продавца → пропустить его целиком.
5. После фиксации транзакции при `APPLY=1`: для товаров без фото скачать `<PHOTOS_BASE_URL>/photos/<имя>.webp` и приложить главным фото с `alt` «Фото для примера» и точкой фокуса. Ошибка одного фото не прерывает остальные: напечатать и продолжить.
6. Ошибка любого workflow (`success?` ложно) → `raise` с текстом ошибки, вся транзакция откатывается.
7. Печатать только строки, начинающиеся с `SEED `: режим, id продавца в виде `sel_…`, число разделов, товаров (создано, пропущено), вариантов, фото. Ключей и секретов не печатать.
8. Настройки магазина, другие каналы и ключи, пользователей и письма скрипт не трогает. Токен ключа не печатать.

## Проверка
Написать spec `deploy/connect-market/server/spec/script/seed_movlaev_spec.rb` (добавлен в зону): скрипт дважды с `APPLY=1` и заглушкой загрузки фото. Проверить: 20 товаров активны, у каждого раздел, цена и варианты; все на канале `movlaev`, ни одного на основном канале; второй запуск ничего не создаёт; без `APPLY` база не изменилась. Запустит его оркестратор после слияния; исполнителю — `ruby -c` для обоих файлов и проверка JSON.

## ❌ Не делать
- [ ] не запускать скрипт на бою и не обращаться к market.cnt.me — это делает оркестратор
- [ ] не менять `spree/`, `packages/`, `client_site/` — upstream и чужая зона
- [ ] не коммитить, не пушить

## Готово, когда
- `ruby -c` → Syntax OK, JSON содержит 20 товаров
- `git status --porcelain` показывает только три файла зоны

## Отчёт
Чеклист шагов с доказательством, отклонения, пример вывода `SEED`, путь worktree.
