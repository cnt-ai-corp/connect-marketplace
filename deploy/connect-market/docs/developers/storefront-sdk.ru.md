# Свой сайт на Connect Market через SDK магазина

Этот гид для разработчиков, которые делают собственный сайт или приложение и продают товары Connect Market. Каталог, корзина, оформление заказа и аккаунты покупателей работают через SDK магазина.

## Что вы сможете сделать

- Показывать каталог: товары, категории, коллекции.
- Собирать корзину и оформлять заказ.
- Входить покупателям через Connect ID.
- Показывать покупателю его заказы и адреса.
- Получать события магазина через webhooks.

## Перед началом

1. Попросите у сотрудников Connect Market публичный ключ `pk_…`. Он открыт, его можно хранить в браузерном коде. Секретный ключ `sk_…` сайту не нужен и в сайт не попадает.
2. Вход через Connect ID работает только для адресов, которые зарегистрированы в Connect ID. Чтобы зарегистрировать адрес вашего сайта, напишите `support@cnt.me`. <!-- TODO: уточнить, кто утверждает адреса сайтов для Connect ID. -->

## Установка

```
pnpm add @spree/sdk@npm:@cnt-ai/market-sdk
```

Пакет публикуется как `@cnt-ai/market-sdk`. В коде вы пишете `import ... from '@spree/sdk'`: эта запись подключает пакет `@cnt-ai/market-sdk` под именем `@spree/sdk`.

## Клиент

```ts
import { createClient } from '@spree/sdk'

const client = createClient({
  baseUrl: 'https://market.cnt.me',
  publishableKey: process.env.CONNECT_MARKET_PUBLISHABLE_KEY!,
  locale: 'ru',
  currency: 'RUB',
  country: 'RU',
})
```

Поля настройки:

- `baseUrl` — адрес сервера Connect Market.
- `publishableKey` — ключ `pk_…`.
- `locale`, `currency`, `country` — язык, валюта и страна по умолчанию. Их можно поменять позже методами `setLocale`, `setCurrency`, `setCountry`.
- `channel` — код канала продаж, если он нужен.
- `fetch` — своя реализация `fetch`, если нужна.
- `retry` — настройки повторов. По умолчанию включены. `retry: false` выключает повторы.

## Каталог

```ts
// Товары: страницы, фильтры, сортировка
const { data, meta } = await client.products.list({
  limit: 20,
  page: 1,
  search: 'футболка',
  price_gte: '1000',
  expand: ['variants', 'media'],
})

// Один товар по ID или по slug
const product = await client.products.get('spree-tote', { expand: ['variants'] })

// Категории и коллекции
const categories = await client.categories.list({ limit: 25 })
const collection = await client.collections.products.list('summer-2026', { limit: 20 })
```

Список возвращает `data` и `meta` с данными о страницах. Цены приходят строками, не числами: деньги нельзя считать как дробные числа.

## Корзина и оформление заказа

Порядок вызовов такой же, как у покупателя на сайте:

1. Создайте корзину: `client.carts.create()`. В ответе есть `id` и `token`.
2. Храните `token` на своем сервере. Он нужен для всех следующих вызовов этой корзины. Передавайте его как `{ spreeToken: token }`.
3. Добавьте товар: `client.carts.items.create(cartId, { variant_id, quantity }, { spreeToken })`.
4. Укажите email и адреса: `client.carts.update(cartId, { email, shipping_address, use_shipping: true }, { spreeToken })`.
5. Выберите доставку. Адрес создает отправления с доступными тарифами. Выберите тариф: `client.carts.fulfillments.update(cartId, fulfillmentId, { selected_delivery_rate_id }, { spreeToken })`.
6. Оплатите.
   - Оплата без провайдера (чек, перевод): `client.carts.payments.create(cartId, { payment_method_id }, { spreeToken })`. Заказ создается сразу.
   - Оплата через провайдера (например, Stripe): `client.carts.paymentSessions.create(cartId, { payment_method_id }, { spreeToken })`. Браузер подтверждает платеж через SDK провайдера, затем сервер вызывает `client.carts.paymentSessions.complete(cartId, sessionId, {}, { spreeToken })`.
7. Завершите корзину: `client.carts.complete(cartId, { spreeToken })`. Ответ — заказ. В маркетплейсе это может быть группа заказов по одному заказу на каждого продавца. Проверяйте это функцией `isOrderGroup`.

Данные карты никогда не попадают на ваш сервер, если вы используете платежную сессию провайдера. Форма оплаты провайдера отправляет данные карты напрямую провайдеру.

Пример полного оформления есть в `packages/sdk/flows/checkout.ts` в репозитории Connect Market.

## Вход покупателя через Connect ID

Вход идет по схеме «код авторизации с PKCE», без передачи токенов провайдера в браузер.

1. Ваш сервер создает `state` и пару PKCE: `code_verifier` и `code_challenge` (метод S256). Сохраните `state` и `code_verifier` в httpOnly-cookie на 10 минут.
2. Перенаправьте браузер на страницу входа Connect ID с `client_id`, `response_type=code`, `scope=openid email profile`, `state`, `code_challenge` и `code_challenge_method=S256`.
3. Connect ID возвращает браузер на адрес вашего сайта с `code` и `state`. Сравните `state` с сохраненным значением. Если не совпадает, откажите.
4. Обменяйте код на сессию покупателя на сервере:

```ts
const auth = await client.auth.login({
  provider: 'zitadel',
  code,
  code_verifier,
})
// auth: { token, refresh_token, user }
```

Важно:

- Ключ провайдера на сервере Connect Market — `zitadel`, а не `connect_id`.
- Адрес перенаправления (`redirect_uri`) задан на сервере для каждой регистрации. Клиент его не передает. Адрес должен совпадать с зарегистрированным в Connect ID. Как регистрировать адреса сайтов сторонних разработчиков, пока не решено: см. раздел «Перед началом».
5. Сохраните `token` и `refresh_token` в httpOnly, Secure и SameSite=Lax cookie. Не храните их в `localStorage`.
6. Обновляйте сессию, когда `token` истекает:

```ts
const fresh = await client.auth.refresh({ refresh_token })
// Сохраните новые fresh.token и fresh.refresh_token: старый refresh_token больше не действует.
```

7. Выход: `client.auth.logout({ refresh_token })`. Он отзывает refresh-токен.

У покупателя может не быть email. Connect ID не требует email, и сервер создает аккаунт с синтетическим адресом. Не требуйте email при входе, при регистрации и в своих формах. Показывайте email только тогда, когда он есть.

## Заказы и адреса покупателя

Эти вызовы требуют токен покупателя (`token`), а не `spreeToken` гостевой корзины:

```ts
const me = await client.customer.get({ token })
const orders = await client.customer.orders.list({ limit: 10 }, { token })
const addresses = await client.customer.addresses.list({}, { token })
```

Гостевая корзина не дает доступа к адресам покупателя.

## События (webhooks)

- Адреса для webhooks создают сотрудники Connect Market. Попросите их создать адрес вашего сайта и передайте вам секрет.
- Каждую доставку проверяйте функцией `verifyWebhookSignature`. Она принимает тело запроса как строку, заголовки `X-Spree-Webhook-Signature` и `X-Spree-Webhook-Timestamp` и секрет. Проверка отклоняет события старше 5 минут.
- Отвечайте кодом 2xx быстро. Тяжелую работу делайте после ответа или в очереди.

```js
import { verifyWebhookSignature } from '@spree/sdk/webhooks'
```

Полный рабочий пример с сервером на `node:http` лежит в `deploy/connect-market/examples/storefront-sdk/webhook.mjs`.

## Ошибки и ограничения

- `401` — токен не передан, истек или неверен. Обновите сессию или войдите снова.
- `403` — у вас нет прав на этот ресурс, например чужой заказ.
- `404` — ресурс не найден или не принадлежит вашему магазину.
- `422` — запрос не прошел проверку. Тело ответа объясняет, какое поле неверно.
- `429` — слишком много запросов. Подождите время из заголовка `Retry-After`.

SDK повторяет запросы при `429` и ошибках `500`, `502`, `503`, `504`. Настройка `retry` задает число повторов, задержку и список кодов. `retry: false` выключает повторы. Повторы не заменяют собственную логику: при `422` повтор ничего не исправит.

## Свой сайт продавца

Если у продавца есть собственный сайт, его ключ `pk_…` привязан к каналу этого сайта. Сервер отдаёт такому ключу только товары и данные этого сайта: другие магазины и каналы для него недоступны.

Сайт продавца отдаёт свои тексты и контакты (название, призыв, WhatsApp, Telegram, адрес, часы работы) через расширение клиента. Расширение добавляется одной строкой:

```ts
import { createClient, defineStoreExtension } from '@spree/sdk'

const site = defineStoreExtension('site', ({ request }) => ({
  get: () => request('GET', '/connect/site'),
}))

const client = createClient({
  baseUrl: 'https://market.cnt.me',
  publishableKey: process.env.CONNECT_MARKET_PUBLISHABLE_KEY!,
}).extend(site)

const { data } = await client.site.get()
console.log(data.settings.title, data.url)
```

Ответ содержит `domain`, `url`, `seller` (id и название продавца), `root_category_id` и `settings`. Тексты меняет сам продавец в панели или через AI-агента, поэтому их не нужно вписывать в код сайта. Если ключ не привязан к сайту, сервер отвечает `404`.

### Заказ с сайта

Когда покупатель отправляет заказ в мессенджер, сайт одновременно создаёт заказ на маркетплейсе. Запрос идёт с ключом `pk_…` этого сайта, тем же способом, что и `GET /connect/site`:

```http
POST /api/v3/store/connect/orders
x-spree-api-key: pk_…
Content-Type: application/json

{
  "reference": "M-ABC234",
  "messenger": "whatsapp",
  "items": [{ "variant_id": "variant_…", "quantity": 2 }]
}
```

- `reference`: код из 6–20 заглавных латинских букв, цифр и дефисов. Тот же код в сообщении покупателю.
- `messenger`: `whatsapp` или `telegram`.
- `items`: от 1 до 50 строк. `quantity` — целое от 1 до 99. Цену сервер берёт из базы, поле `price` в строке игнорируется.

Ответы:

| Код | Что значит |
| --- | --- |
| `201` | Заказ создан. В `data` есть `number`, `reference`, `total` (строка), `currency`. |
| `200` | Тот же код уже оформлен. Тело то же, второй заказ не создаётся. |
| `202` | Тот же код сейчас оформляется. Повторите запрос через несколько секунд. |
| `404` | Ключ не привязан к сайту продавца. |
| `422` | Неверные данные или товара не хватает. Заказа не создано, тот же код можно отправить снова. |
| `429` | Больше 60 запросов в минуту с этого ключа. |

Ответ не содержит данных покупателя и `id` заказа. Если запрос не удался, чат всё равно открыт: тот же код можно отправить снова.

### Рассрочка с сайта

Покупатель может оплатить заказ частями. Сайт сначала проверяет, доступна ли рассрочка, затем создаёт заявку и отправляет покупателя на страницу подтверждения. Заказ появляется у продавца только после того, как рассрочка оформлена.

Проверка доступности:

```http
GET /api/v3/store/connect/installments/availability
x-spree-api-key: pk_…
```

Ответ: `{ "data": { "available": true } }`. Ответ не кэшируется.

Создание заявки:

```http
POST /api/v3/store/connect/installments
x-spree-api-key: pk_…
Content-Type: application/json

{
  "key": "2f7c…-uuid",
  "items": [{ "variant_id": "variant_…", "quantity": 1 }],
  "contact": { "name": "Анна", "phone": "+7 900 000-00-00", "address": "Москва, ул. Примерная, 1", "comment": "" }
}
```

- `key`: UUID, новый для каждой попытки. Тот же `key` и та же корзина возвращают ту же заявку, второй заказ не создаётся.
- `name`: от 2 до 100 знаков. `phone`: от 10 до 15 цифр, можно с плюсом в начале; пробелы, скобки и дефисы сервер убирает. `address`: от 5 до 300 знаков. `comment`: до 500 знаков, необязательно.
- Цену сервер берёт из базы. Поле `price` в строке игнорируется.

Ответы:

| Код | Что значит |
| --- | --- |
| `201` | Заявка создана. В `data` есть `token`, `redirect_url`, `total` и `currency`. Отправьте покупателя на `redirect_url`. |
| `202` | Заявка для этого `key` ещё создаётся. Тело `{}`: повторите запрос через несколько секунд. |
| `404` | Ключ не привязан к сайту продавца. |
| `422` | Неверные данные, товара нет на этом сайте, не хватает остатка или рассрочка для этой корзины недоступна. Ничего не создано. |
| `429` | Больше 60 запросов в минуту с этого ключа. |
| `503` | Сервис рассрочки сейчас недоступен. Ничего не создано, можно повторить с тем же `key`. |

С одного телефона можно оформить не больше 5 рассрочек за час.

Статус заявки:

```http
GET /api/v3/store/connect/installments/{token}
x-spree-api-key: pk_…
```

В `data` приходят `status`, `order_number`, `total` и `currency`:

| `status` | Что значит |
| --- | --- |
| `waiting` | Покупатель ещё не подтвердил договор. |
| `finishing` | Договор подписан, заказ оформляется. |
| `completed` | Рассрочка оформлена, заказ создан. Не пишите покупателю «оплачено»: деньги с него не списаны. `order_number` есть только здесь. |
| `declined` | Договор не одобрен, отменён или истёк. Заказа нет. |
| `checking` | Статус уточняется. Спросите позже. |

Токен храните только в cookie с флагом `HttpOnly` и не передавайте его в адресе страницы. Чужой или неизвестный токен отвечает одинаково: `404`. Ответы не содержат имени, телефона и адреса покупателя.

## Безопасность

- Никогда не кладите секретный ключ `sk_…` в сайт, в браузерный код или в репозиторий.
- Храните токены покупателя только в httpOnly-cookie.
- Проверяйте каждую подпись webhook. Не принимайте события без проверки.
- Все секреты берите из переменных окружения.

## Что дальше

- Интеграции продавцов: [`../seller-integrations.ru.md`](../seller-integrations.ru.md)
- Автоматизация back-office через admin SDK: [`admin-sdk.ru.md`](admin-sdk.ru.md)
- AI-агенты покупателей через MCP: [`../mcp/buyers.ru.md`](../mcp/buyers.ru.md)
