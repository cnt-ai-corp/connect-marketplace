# ТЗ seller-sites-2: MCP продавца — полный контроль над товарами и сайтом
Статус: принято
Исполнитель: haiku

## Цель
AI-агент продавца создаёт товар с размерами, цветами, фото и остатками и управляет своим сайтом. Адреса и поля — в `docs/plans/connect-market-seller-sites.md`; эти endpoint'ы параллельно пишет другой исполнитель.

## Контекст
- Образцы: `deploy/connect-market/server/app/agent_tools/connect_market/seller_tools/{create_product,update_product,get_product}.rb`; регистрация — `config/initializers/connect_market_seller_mcp.rb`; наборы — `lib/connect_market/seller_mcp/server.rb`.
- Seller API товара: `spree/api/app/controllers/spree/api/v3/seller/products_controller.rb`. Массив `variants` заменяет весь набор: вариант, которого нет в массиве, удаляется. Файлы: `POST /api/v3/seller/files` (`file_upload_request_schema.rb`), нужен scope `write_seller_profile`.
- Продавец не добавляет новые опции и значения: незнакомое имя → 422.

## Зона ответственности (от `deploy/connect-market/`)
Создать в `server/app/agent_tools/connect_market/seller_tools/`: `list_catalog_options.rb`, `update_variant.rb`, `create_photo_upload.rb`, `add_photo.rb`, `get_site.rb`, `update_site.rb`, `save_section.rb`, `place_product.rb`.
Изменить: `create_product.rb`, `update_product.rb`, `set_product_status.rb`, `server/config/initializers/connect_market_seller_mcp.rb`, `server/lib/connect_market/seller_mcp/server.rb`, `server/spec/requests/connect_market/seller_mcp_spec.rb`, `docs/mcp/sellers.ru.md`, `docs/developers/storefront-sdk.ru.md`.

## Шаги
1. `list_catalog_options` (`read_products`): типы товара, опции со значениями (`name`, `label`), склады продавца — три запроса через `ApiDispatch`; недоступный по правам список → `null`, а не ошибка всего ответа.
2. `create_product`: добавить `product_type_id`, `slug`, `meta_title`, `meta_description`, `variants` (`type: :array, items: :object`). Элемент: `{ options: {size: "L", color: "grey"}, price, sku, stock }`. Инструмент превращает его в формат API: `options` → массив `{name, value}`, `price` → `prices` с валютой, `stock` → `stock_levels` на складе продавца по умолчанию (найти запросом складов). Есть `variants` → верхний `prices` не отправлять; цена варианта по умолчанию — `price`.
3. `update_variant` (`write_products`): `product_id`, `variant_id`, любые из `price`, `currency`, `stock`, `sku`. Прочитать товар, отправить `PATCH` со **всеми** вариантами: остальные — только `{id}`, изменяемый — `{id, …}`. Варианта нет → ошибка без записи.
4. `update_product`: если в `attributes` есть `variants`, вернуть ошибку с советом использовать `update_variant`: частичный список удалил бы размеры. В описании перечислить `name, description, slug, meta_title, meta_description, product_type_id`.
5. `create_photo_upload` (`write_media`): `filename`, `content_type` (только image/jpeg, image/png, image/webp), `byte_size`, `checksum` → ответ `POST /files` (адрес загрузки, заголовки, `signed_id`). `add_photo` (`write_products`): `product_id`, `signed_id`, `alt` → `PATCH` товара с `media: [{signed_id, alt}]`. Параметра с адресом картинки нет: сервер не скачивает чужие адреса.
6. `get_site` (`read_seller_profile`), `update_site` (`write_seller_profile`, `settings` объект), `save_section` (`write_products`: `name`, `slug`, необязательные `id`, `description`, `meta_title`, `meta_description`; есть `id` → PATCH), `place_product` (`write_products`: `id`, `own_site`, `marketplace`, `section_ids`).
7. Новые инструменты сайта — набор `site`; добавить его в `DEFAULT_TOOLSETS`. Тексты `INSTRUCTIONS`, `create_product`, `set_product_status`: товар продавца со своим сайтом сразу выходит на этот сайт, на маркетплейс — после решения сотрудников.
8. `sellers.ru.md`: новые инструменты и права, раздел «Свой сайт», пример «добавь товар с размерами и фото» по шагам. `storefront-sdk.ru.md`: раздел «Свой сайт продавца»: ключ, привязанный к каналу, и расширение `defineStoreExtension('site', ({ request }) => ({ get: () => request('GET', '/connect/site') }))`. Простой русский язык, без слова Spree в тексте (имена пакетов и заголовков можно).

## Тесты — добавить в `seller_mcp_spec.rb`
1. `tools/list` с полными правами содержит 16 инструментов; только с `read_products` пишущих нет.
2. `create_product` с двумя вариантами создаёт товар с двумя ценами и остатками.
3. `update_variant` меняет цену одного варианта, второй остаётся на месте.
4. `update_product` с `variants` → ошибка, товар не изменился.
5. `get_site`, `update_site`, `save_section`, `place_product` работают для продавца с сайтом (`ConnectMarket::SellerSites::Provision.call(seller:, domain: 'shop.example', code: 'shop')`); товар другого продавца → ошибка.
Существующий тест на число инструментов обновить.

## ❌ Не делать
- [ ] не менять файлы вне зоны, `spree/`, `packages/` — чужие зоны
- [ ] не создавать классы `SellerSite*`: их пишет параллельный исполнитель
- [ ] не коммитить, не пушить, не обращаться к бою

## Готово, когда
- `ruby -c` для каждого изменённого файла Ruby → Syntax OK. Spec целиком запустит оркестратор после слияния
- `git status --porcelain` показывает только файлы зоны

## Отчёт
Чеклист шагов с доказательством, отклонения, путь worktree.
