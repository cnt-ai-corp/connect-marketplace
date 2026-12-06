# Интеграции для продавцов: товары и заказы из своего сайта или из AI-агента

Этот гид для разработчиков продавца. Он нужен, если вы хотите управлять каталогом и заказами магазина со своего сайта, из скрипта или через AI-агента.

## 1. Что это даёт

- Ваш сайт или скрипт создаёт и меняет товары и остатки.
- Скрипт читает заказы и отмечает отправки.
- AI-агент (например, Claude Code) делает то же самое через MCP.

Ключ дает доступ только к магазину одного продавца и только к тем правам, которые вы выбрали.

## 2. Ключ API

**Где создать.** В панели продавца откройте **Команда** и найдите карточку **API keys and integrations**. Она появляется под списком участников команды.

**Права (scopes).** Выберите только нужные. Список выдаёт endpoint `GET /api/v3/seller/connect/api_key_scopes`.

| Право | Что разрешает |
| --- | --- |
| `read_products` | читать товары |
| `write_products` | создавать и менять товары, менять статус |
| `read_media` / `write_media` | читать и менять фото и файлы товаров |
| `read_stock` / `write_stock` | читать и менять остатки |
| `read_orders` | читать заказы |
| `write_orders` | менять заказы |
| `read_fulfillments` / `write_fulfillments` | читать отправки и отмечать их как отправленные |
| `read_product_types` | читать типы товаров (только чтение) |
| `read_delivery_methods` / `write_delivery_methods` | читать и менять способы доставки |
| `read_package_types` / `write_package_types` | читать и менять типы упаковки |
| `read_seller_profile` / `write_seller_profile` | читать и менять профиль продавца |
| `read_seller_earnings` | читать баланс и начисления (только чтение) |
| `read_dashboard` | читать сводку (только чтение) |

**Ключ показывается один раз.** Сразу после создания скопируйте его в хранилище секретов. Позже панель покажет только начало ключа, например `csk_AbC12345`.

**Ключ действует от имени человека, который его создал.** Ключ работает, пока этот человек состоит в команде продавца. Если он покинул продавца, ключ перестаёт работать.

**Срок действия.** При создании можно указать дату окончания. Без даты ключ действует, пока вы его не отзовёте.

**Как отозвать.** В той же карточке нажмите отзыв у нужного ключа. Отозванный ключ сразу перестаёт работать. Запись остаётся в списке со статусом `revoked`. Ключ не может отзывать ключи: это делает только человек в панели.

## 3. Запросы

Базовый адрес: `https://market.cnt.me/api/v3/seller`.

Каждый запрос отправляет два заголовка:

- `Authorization: Bearer csk_…` — ваш ключ;
- `X-Spree-Seller-Id: sel_…` — id продавца.

**Список товаров:**

```bash
curl https://market.cnt.me/api/v3/seller/products \
  -H "Authorization: Bearer $CONNECT_MARKET_KEY" \
  -H "X-Spree-Seller-Id: $CONNECT_MARKET_SELLER_ID"
```

**Создание товара.** Тело такое же, как у инструмента `create_product` в MCP. Цена передаётся строкой, а не числом.

```bash
curl -X POST https://market.cnt.me/api/v3/seller/products \
  -H "Authorization: Bearer $CONNECT_MARKET_KEY" \
  -H "X-Spree-Seller-Id: $CONNECT_MARKET_SELLER_ID" \
  -H "Content-Type: application/json" \
  -d '{"name": "Кружка ручной работы", "description": "Керамика, глазурь вручную.", "prices": [{"amount": "1990.00", "currency": "RUB"}]}'
```

**Ошибки:**

| Статус | Что значит | Что делать |
| --- | --- | --- |
| 401 | Ключ неверный, отозван, истёк или его владелец покинул продавца | Проверьте ключ в панели. Создайте новый, если нужно |
| 403 | Не хватает права или указан чужой продавец в `X-Spree-Seller-Id` | Добавьте право в ключ (создайте новый ключ) или проверьте id |
| 429 | Слишком много запросов | Подождите и повторите запрос |

Ключ не открывает вход в аккаунт, профиль пользователя, команду, приглашения, онбординг и профиль магазина. Для этих действий нужна сессия в панели.

## 4. SDK

Пакет публикуется как `@cnt-ai/market-seller-sdk`. В коде импорт остаётся `@spree/seller-sdk`.

```
pnpm add @spree/seller-sdk@npm:@cnt-ai/market-seller-sdk
```

Клиент создаётся фабрикой `createSellerClient`:

```js
import { createSellerClient } from '@spree/seller-sdk'

const client = createSellerClient({
  baseUrl: 'https://market.cnt.me',
  jwtToken: process.env.CONNECT_MARKET_KEY,
  sellerId: process.env.CONNECT_MARKET_SELLER_ID,
})
```

- `baseUrl` — только адрес сайта. SDK добавляет путь `/api/v3/seller` сам.
- `jwtToken` — здесь передаётся ваш ключ `csk_…`. Имя поля взято от входа в панель, но SDK отправляет значение как есть в заголовке `Authorization: Bearer`, и сервер принимает ключ.
- `sellerId` — id продавца. SDK отправляет его в заголовке `X-Spree-Seller-Id`.

Три вызова:

```js
// Список товаров
const { data: products } = await client.products.list({ limit: 25 })

// Создание товара
const product = await client.products.create({
  name: 'Кружка ручной работы',
  description: 'Керамика, глазурь вручную.',
  prices: [{ currency: 'RUB', amount: '1990.00' }],
})

// Список заказов
const { data: orders } = await client.orders.list({ limit: 25 })
```

Ошибки приходят как `SpreeError` с полями `status`, `code` и `details`.

Готовый скрипт: [examples/seller-sync](../examples/seller-sync/README.md).

## 5. MCP для AI-агента

Агент подключается к `https://market.cnt.me/api/v3/seller/mcp` тем же ключом. В Claude Code команда такая:

```
claude mcp add --transport http connect-market-seller https://market.cnt.me/api/v3/seller/mcp \
  --header "Authorization: Bearer csk_…" --header "X-Spree-Seller-Id: sel_…"
```

Агент видит только те инструменты, которые разрешают права ключа.

| Инструмент | Право | Что делает |
| --- | --- | --- |
| `list_products` | `read_products` | список товаров, по 25 на страницу, поиск по названию |
| `get_product` | `read_products` | товар целиком: варианты, цены, остатки, фото |
| `create_product` | `write_products` | создаёт товар с одной ценой |
| `update_product` | `write_products` | меняет поля товара, например название |
| `set_product_status` | `write_products` | `active` отправляет товар на модерацию маркетплейса, `draft` снимает с продажи, `archived` архивирует |
| `list_orders` | `read_orders` | список заказов, по 25 на страницу |
| `get_order` | `read_orders` | заказ целиком: позиции и отправки |
| `fulfill_order` | `write_fulfillments` | отмечает отправку как отправленную, с номером отслеживания |

**Важно.** `set_product_status` с `active` не публикует товар сразу. Товар попадает на модерацию и появится на витрине после одобрения.

## 6. Безопасность

- **Ключ храните на сервере.** Никогда не кладите его в код браузера, в публичный репозиторий или в лог.
- **Один ключ на одну интеграцию.** Тогда при утечке отзывается только одна интеграция.
- **Минимум прав.** Для остатков хватит `write_stock`. Для отправок — `write_fulfillments`.
- **Отзовите ключ при утечке.** Сразу после этого создайте новый и обновите хранилище секретов.
- **Меняйте ключи.** Создайте новый, проверьте работу, затем отзовите старый.

## 7. Для сотрудников маркетплейса

Сотрудники маркетплейса подключают свой AI-агент к MCP через вход по OAuth. Инструкция для них: [подключение MCP для сотрудников](../README.md#ai-agents-mcp-for-staff).

## Смотрите также

- [Автоматизация back office: admin SDK](developers/admin-sdk.ru.md)
- [Интеграция витрины через Store SDK](developers/storefront-sdk.ru.md)
