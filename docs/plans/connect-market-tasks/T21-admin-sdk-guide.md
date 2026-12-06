# T21 — Developer guide: back-office automation (admin SDK)

Read `README.md` in this folder first. This task depends only on the published `@cnt-ai/market-admin-sdk`: check it with `npm view @cnt-ai/market-admin-sdk version`.

## Goal

Connect Market staff, or a contractor they trust, automate the back office: catalogue imports, price and stock updates, order exports, webhooks. They use our admin SDK. Write one Russian guide and one runnable example. Check every method name in `packages/admin-sdk/src/admin-client.ts`.

## You own these files (create them)

- `deploy/connect-market/docs/developers/admin-sdk.ru.md`
- `deploy/connect-market/examples/admin-sdk/package.json`
- `deploy/connect-market/examples/admin-sdk/index.mjs`
- `deploy/connect-market/examples/admin-sdk/README.md`

## Forbidden

- Every other file.
- Brand words in prose.
- Real keys. Read them from env: `CONNECT_MARKET_URL`, `CONNECT_MARKET_SECRET_KEY`.

## Step 1 — read (do not edit)

- `packages/admin-sdk/src/client.ts` and `index.ts`: `createAdminClient` and its config (secret key, or token).
- `packages/admin-sdk/src/admin-client.ts`: the `products`, `stockItems`/`stockLevels`, `orders`, `exports`, `imports`, `webhookEndpoints` and `webhookEvents` groups. Use the real names.
- `spree/api/app/models` or `spree/core/app/models/spree/api_key.rb`: secret keys (`sk_`) grant full store access. Who creates them: Settings → API keys in the dashboard (check the dashboard route names).
- `deploy/connect-market/README.md`, the "AI agents (MCP) for staff" section (T06).

## Guide contents (Russian)

1. **Когда это нужно.** Scripts and server-to-server jobs. For a person working with an AI agent, use the staff MCP instead (link `../mcp/staff.ru.md`).
2. **Ключ.**
   - A secret key `sk_…` is created by an administrator in Settings → API keys. It grants full access to the store.
   - Keep it only on a server, in a secret store, never in git.
   - One key per integration.
   - How to revoke it.
3. **Установка.**
   ```
   pnpm add @spree/admin-sdk@npm:@cnt-ai/market-admin-sdk
   ```
4. **Клиент.** `createAdminClient({ baseUrl, secretKey })`; check the option name.
5. **Типовые задачи.** Each with a short code sample:
   - find products and update a price (money as a string);
   - set stock levels;
   - list new orders since a date;
   - start a CSV export and download it when it is ready;
   - create a webhook endpoint and list event names.
6. **Ошибки и лимиты.** 401, 403, 404, 422 and 429 with `Retry-After`. Idempotency keys for writes, if the SDK supports them (check `Idempotency-Key` in the client).
7. **Безопасность.**
   - Rotate keys.
   - Give the least access: a secret key cannot be narrowed, so prefer the staff MCP with OAuth scopes when a person is involved.
   - Keep audit logs.
8. **Что дальше.** Links to `storefront-sdk.ru.md`, `../seller-integrations.ru.md` and `../mcp/staff.ru.md`.

## Example

- `package.json`: `"type": "module"`, dependency `"@spree/admin-sdk": "npm:@cnt-ai/market-admin-sdk@^<latest>"`.
- `index.mjs`: read env; list the 5 newest orders (number, state, total as a string) and the 5 lowest-stock variants. Exit 1 with a clear message if the key is missing. Read-only: no writes.
- `README.md`: how to run it.

## Checks

```bash
cd /Users/zurabmagomadov/projects/connect-marketplace/deploy/connect-market/examples/admin-sdk
node --check index.mjs
npm install --no-audit --no-fund && node -e "import('@spree/admin-sdk').then(m => console.log(typeof m.createAdminClient))"
```

It must print `function`. Delete `node_modules` and `package-lock.json` afterwards. Do not run against production.

## Checklist

- [ ] Every method and option checked in the SDK.
- [ ] Russian, plain, no brand words outside code.
- [ ] The example is read-only and passes the checks.
- [ ] Only the listed files created.
