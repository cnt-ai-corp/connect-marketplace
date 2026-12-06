# Автоматизация back office: admin SDK

Этот гид для разработчиков, которые пишут скрипты и серверные задачи: импорт каталога, обновление цен и остатков, выгрузка заказов, вебхуки. Скрипты ходят в API через пакет `@spree/admin-sdk`.

## 1. Когда это нужно

- Скрипт или фоновая задача на сервере работает без участия человека.
- Нужно регулярно синхронизировать товары, цены, остатки или заказы с внешней системой.

Если с API работает человек через AI-агента, используйте MCP для сотрудников: [подключение MCP для сотрудников](../mcp/staff.ru.md). Там доступ выдаётся через OAuth и ограничивается правами этого человека.

## 2. Ключ

- Секретный ключ `sk_…` создаёт администратор в **Settings → API keys** в панели. Создать ключ может тот, кто имеет право на API keys.
- При создании выберите **scope** (права): например `read_orders`, `read_products`, `write_stock`. Ключ получит только эти права.
- Scope нельзя изменить после создания. Чтобы расширить или сузить права, создайте новый ключ и отзовите старый.
- Ключ действует только в одном магазине.
- Храните ключ только на сервере, в хранилище секретов (менеджер секретов платформы или переменные окружения сервера). Никогда не кладите его в git, в код и в логи.
- Один ключ на одну интеграцию. Тогда при утечке отзывается только одна интеграция.

**Как отозвать ключ.** В панели откройте ключ в **Settings → API keys** и отзовите его. Или вызовите `client.apiKeys.revoke(id)`. Отозванный ключ сразу перестаёт работать. Запись остаётся для истории.

## 3. Установка

```
pnpm add @spree/admin-sdk@npm:@cnt-ai/market-admin-sdk
```

Имя `@spree/admin-sdk` остаётся в коде импорта. Пакет публикуется как `@cnt-ai/market-admin-sdk`.

## 4. Клиент

```js
import { createAdminClient } from '@spree/admin-sdk'

const client = createAdminClient({
  baseUrl: process.env.CONNECT_MARKET_URL,        // адрес магазина, например https://market.cnt.me
  secretKey: process.env.CONNECT_MARKET_SECRET_KEY,
})
```

- `baseUrl` — только адрес сайта, без `/api/v3/admin`. SDK добавляет путь сам.
- `secretKey` — секретный ключ. Клиент передаёт его в заголовке `X-Spree-Api-Key`.
- Не передавайте одновременно `secretKey` и `jwtToken`. Это разные способы входа.

## 5. Типовые задачи

Все суммы — строки, например `'19.99'`. Числа с плавающей точкой для денег не используем.

### Найти товар и поменять цену

```js
// Находим вариант по артикулу (SKU).
const { data: variants } = await client.variants.list({ sku_cont: 'TSHIRT-M', limit: 5 })
const variant = variants[0]

// Берём цены варианта.
const full = await client.variants.get(variant.id, { expand: ['prices'] })
const usd = full.prices.find((price) => price.currency === 'USD')

// Меняем сумму. Значение передаём строкой.
await client.prices.update(usd.id, { amount: '24.90' })
```

### Установить остатки

```js
// count_on_hand — итоговое количество на складе, не разница.
const { stock_level_count } = await client.stockLevels.bulkUpsert({
  stock_levels: [
    {
      variant_id: 'variant_k5nR8xLq',
      stock_location_id: 'sloc_UkLWZg9DAJ',
      count_on_hand: 42,
    },
  ],
})
console.log(`Обновлено строк: ${stock_level_count}`)
```

Каждое изменение записывается в историю движения товара.

### Получить новые заказы с даты

```js
// Черновики без даты оформления не попадают в выборку.
const since = '2026-12-01T00:00:00Z'
for (let page = 1; ; page++) {
  const { data: orders } = await client.orders.list({
    completed_at_gt: since,
    sort: 'completed_at',
    limit: 100,
    page,
  })
  if (orders.length === 0) break

  for (const order of orders) {
    console.log(order.number, order.status, order.total, order.currency)
  }
}
```

Сохраняйте дату последнего заказа, который вы обработали, и передавайте её как `since` при следующем запуске.

### Выгрузить CSV и скачать его

```js
const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms))

// Запускаем выгрузку заказов.
let job = await client.exports.create({
  type: 'orders',
  record_selection: 'filtered',
  search_params: { completed_at_not_null: true },
})

// Ждём, пока файл будет готов.
while (!job.done) {
  await sleep(5000)
  job = await client.exports.get(job.id)
}

// download_url — путь, а не полный адрес. Скачиваем с тем же ключом.
const response = await fetch(new URL(job.download_url, process.env.CONNECT_MARKET_URL), {
  headers: { 'X-Spree-Api-Key': process.env.CONNECT_MARKET_SECRET_KEY },
})
if (!response.ok) throw new Error(`Скачивание не удалось: ${response.status}`)
await writeFile('orders.csv', await response.text())
```

Добавьте в начало файла: `import { writeFile } from 'node:fs/promises'`.

Выгрузка доступна только если у ключа есть право читать тот тип данных, который вы выгружаете. Для заказов это `read_orders`.

### Создать вебхук и посмотреть имена событий

```js
const endpoint = await client.webhookEndpoints.create({
  name: 'Склад',
  url: 'https://erp.example.com/hooks/orders',
  active: true,
  subscriptions: ['order.placed'],
})

// secret_key показывается только один раз. Сохраните его сразу в секретном хранилище.
// Им проверяется подпись входящих запросов.
saveToSecretStore(endpoint.secret_key) // ваша функция, например запись в менеджер секретов

const { data: events } = await client.webhookEvents.list()
console.log(events.map((event) => event.name))
```

Подписка может содержать имена событий или шаблоны с `*`. Список имён возвращает `webhookEvents.list()`.

## 6. Ошибки и лимиты

Ошибки приходят как `SpreeError` с полями `status`, `code` и `details`.

```js
import { SpreeError } from '@spree/admin-sdk'

try {
  await client.prices.update(usd.id, { amount: '24.90' })
} catch (error) {
  if (error instanceof SpreeError) {
    console.error(error.status, error.code, error.details)
  }
  throw error
}
```

| Статус | Что значит | Что делать |
| --- | --- | --- |
| 401 | Ключ не передан, неверный или отозван | Проверьте переменную окружения и статус ключа в панели |
| 403 | У ключа нет нужного scope | Создайте новый ключ с нужными правами |
| 404 | Объект не найден в этом магазине | Проверьте id |
| 422 | Данные не прошли проверку | Прочитайте `details` и исправьте запрос. Повтор не поможет |
| 429 | Слишком много запросов | SDK ждёт время из заголовка `Retry-After` и повторяет запрос |

**Повторы.** По умолчанию SDK повторяет запрос при 429, 500, 502, 503 и 504. Для записей повтор безопасен, потому что SDK отправляет заголовок `Idempotency-Key`. При повторе он использует тот же ключ. Так заказ или цена не появятся дважды. Чтобы выключить повторы, передайте `retry: false` в `createAdminClient`.

**Свой ключ идемпотентности.** Передайте его последним аргументом. Длина до 255 символов.

```js
await client.prices.update(usd.id, { amount: '24.90' }, { idempotencyKey: 'price-tshirt-m-2026-12-07' })
```

Используйте свой ключ, если скрипт может запуститься дважды для одного и того же действия. Например, когда он перезапускается после сбоя.

## 7. Безопасность

- **Меняйте ключи.** Раз в несколько месяцев и сразу после смены сотрудника, который знал ключ. Порядок: создать новый ключ, положить его в хранилище секретов, проверить запуск, отозвать старый.
- **Давайте минимум прав.** Выбирайте только нужные scope. Например, для остатков хватит `write_stock`. Ключ с `write_all` может всё. Для человека, который работает через агента, используйте MCP для сотрудников: там права выдаются через OAuth и ограничены правами самого человека.
- **Ведите журнал запусков.** Записывайте на своей стороне, какой скрипт, когда и с каким ключом работал. Не записывайте сам ключ.
- **Проверяйте подписи вебхуков.** Отбрасывайте запросы с неверной подписью.

## 8. Что дальше

- [Интеграция витрины через Store SDK](storefront-sdk.ru.md)
- [Интеграции для продавцов](../seller-integrations.ru.md)
- [Подключение MCP для сотрудников](../mcp/staff.ru.md)
