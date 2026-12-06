# T20 — Developer guide: your own website on Connect Market (store SDK)

Read `README.md` in this folder first. This task depends only on the published `@cnt-ai/market-sdk`: check it with `npm view @cnt-ai/market-sdk version`. Read the RFC addendum, decision 21, and the open question about Connect ID for outside storefronts.

## Goal

An outside developer builds their own website or app that sells Connect Market products: catalogue, cart, checkout and buyer accounts. They do it with our store SDK. Write one Russian guide and one runnable example. Describe only what the code really does: check every method name in `packages/sdk/src/store-client.ts`.

## You own these files (create them)

- `deploy/connect-market/docs/developers/storefront-sdk.ru.md`
- `deploy/connect-market/examples/storefront-sdk/package.json`
- `deploy/connect-market/examples/storefront-sdk/index.mjs`
- `deploy/connect-market/examples/storefront-sdk/webhook.mjs`
- `deploy/connect-market/examples/storefront-sdk/README.md`

## Forbidden

- Every other file.
- Brand words in prose: Spree, open source, spreecommerce. Package names such as `@spree/sdk` may appear only inside code and commands.
- Real keys. Read everything from env: `CONNECT_MARKET_URL` (default `https://market.cnt.me`) and `CONNECT_MARKET_PUBLISHABLE_KEY`.

## Step 1 — read (do not edit)

- `packages/sdk/src/client.ts`: `createClient(config)` and its config fields (`baseUrl`, `publishableKey`, `locale`, `currency`, `country`, `fetch`, `retry`).
- `packages/sdk/src/store-client.ts`: the `products`, `categories`, `carts` (items, fulfillments, payment sessions), `orders`, `customer` and `auth` groups.
- `packages/sdk/flows/checkout.ts`: the checkout flow helper, if it is exported.
- `packages/sdk/src/webhooks/index.ts`: `verifyWebhookSignature`.
- `packages/sdk/README.md`: for the shape of the usage, not for its wording.
- The storefront's Connect ID sign-in (`/Users/zurabmagomadov/projects/connect-market-storefront/src/lib/connect-id/` and `src/app/[country]/[locale]/auth/connect-id/`) and our Rails strategy (`deploy/connect-market/server/app/models/connect_id/code_exchange_strategy.rb`): how a site exchanges a Connect ID code for a customer session through `POST /api/v3/store/auth/login`.
- `docs/plans/connect-id-email-optional` rules: the memory note says buyers may have no email, and the guide must say that a buyer's email can be missing.

## Guide contents (Russian, plain, short sentences)

1. **Что вы сможете сделать.** Show the catalogue, build a cart, check out, sign buyers in with Connect ID, show their orders, and receive events.
2. **Перед началом.**
   - Request a publishable key `pk_…` from Connect Market staff. It is public and safe in browser code.
   - Your site's address must be registered with Connect ID before buyers can sign in through it. Say who to ask; leave a placeholder `support@cnt.me` with a TODO comment if unknown.
3. **Установка.**
   ```
   pnpm add @spree/sdk@npm:@cnt-ai/market-sdk
   ```
   Explain the alias in one sentence: you import `@spree/sdk`, and the package comes from `@cnt-ai/market-sdk`.
4. **Клиент.** `createClient({ baseUrl, publishableKey, locale: 'ru', currency: 'RUB', country: 'RU' })`.
5. **Каталог.** List products with paging and filters, one product, categories. Real method names and params.
6. **Корзина и оформление.** Create a cart, keep its token, add an item, set the address, choose delivery, then pay through the payment session flow. Say that card data never touches your server when you use the provider's payment session.
7. **Вход покупателя через Connect ID.**
   - The PKCE redirect;
   - the code exchange through `auth.login` with `provider: 'connect_id'` (check the real param names in the Rails strategy);
   - storing the access and refresh tokens in httpOnly cookies;
   - refresh.
   
   Note: some buyers have no email; never require it.
8. **Заказы покупателя.** `customer` orders and addresses.
9. **События (webhooks).**
   - Endpoints are created by Connect Market staff.
   - Verify every delivery with `verifyWebhookSignature`.
   - Respond 2xx fast.
   - Show `webhook.mjs`.
10. **Ограничения и ошибки.** 401, 403, 404, 422 and 429 (rate limit, `Retry-After`). The SDK retries; explain the `retry` option.
11. **Безопасность.**
    - Never put a secret key `sk_…` in a website.
    - Keep buyer tokens in httpOnly cookies.
    - Verify webhooks.
12. **Что дальше.** Links: seller integrations (`../seller-integrations.ru.md`), back-office automation (`admin-sdk.ru.md`), AI agents (`../mcp/buyers.ru.md`).

## Example

- `package.json`: `"type": "module"`, dependency `"@spree/sdk": "npm:@cnt-ai/market-sdk@^<latest>"`.
- `index.mjs`: create a client from env, print the first 5 products (`id`, `name`, price as a string), create a cart, add the first in-stock variant, print the cart total. Exit 1 with a clear message if the key is missing.
- `webhook.mjs`: a `node:http` server on port 8787 that verifies the signature with `verifyWebhookSignature` (secret from `CONNECT_MARKET_WEBHOOK_SECRET`), prints the event name, and answers 200, or 400 for a bad signature.
- `README.md`: how to run both, in three lines each.

## Checks

```bash
cd /Users/zurabmagomadov/projects/connect-marketplace/deploy/connect-market/examples/storefront-sdk
node --check index.mjs && node --check webhook.mjs
npm install --no-audit --no-fund && node -e "import('@spree/sdk').then(m => console.log(typeof m.createClient, typeof m.verifyWebhookSignature))"
```

The last line must print `function function`. If `verifyWebhookSignature` is not exported from the package root, use the real export path and say so. Delete `node_modules` and `package-lock.json` afterwards. Do not run `index.mjs` against production.

## Checklist

- [ ] Every method, param and header in the guide was checked in the SDK or Rails code.
- [ ] Russian, plain, no brand words outside code.
- [ ] Examples pass `node --check`, and the package import check prints two functions.
- [ ] Secrets only from env.
- [ ] Only the listed files created.
