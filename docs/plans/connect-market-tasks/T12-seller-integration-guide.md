# T12 — Seller integration guide

Read `README.md` in this folder first. T07, T08, T10 and T11 must be finished. Read their files before writing; describe only what exists.

## Goal

One guide, in Russian, for a seller's developer who wants to manage the seller's catalogue and orders from their own website, or through an AI agent. Also one small runnable example.

## You own these files (create them)

- `deploy/connect-market/docs/seller-integrations.ru.md`
- `deploy/connect-market/examples/seller-sync/package.json`
- `deploy/connect-market/examples/seller-sync/index.mjs`
- `deploy/connect-market/examples/seller-sync/README.md`

## Forbidden

- Everything else. No secrets in examples: read the key from `process.env.CONNECT_MARKET_KEY`.
- The words Spree, open source and spreecommerce in prose. Package names such as `@spree/seller-sdk` are allowed only inside code.

## Guide contents (`seller-integrations.ru.md`)

Plain Russian, short sentences, headings:

1. **Что это даёт.** The seller's site or script can create and update products and stock, read orders, and mark shipments as sent. An AI agent can do the same through MCP.
2. **Ключ API.**
   - Where to create it: seller panel → Команда → «API keys and integrations».
   - Scopes: list the real scope keys that the `api_key_scopes` endpoint returns. Get them from T08's spec, or with `bin/rails runner 'puts Spree.permissions.grantable_keys(:seller)'` on the runner.
   - The key is shown once.
   - A key acts for the person who created it. If they leave the seller, the key stops working.
   - How to revoke.
   - Expiry.
3. **Запросы.**
   - Base URL `https://market.cnt.me/api/v3/seller`.
   - Headers: `Authorization: Bearer csk_…` and `X-Spree-Seller-Id: sel_…`.
   - One `curl` example: list products.
   - One `curl` example: create a product. Take the body from T10's `create_product` tool or the seller products request spec.
   - Errors: 401 means a bad, revoked or expired key; 403 means a scope is missing or the seller is wrong; 429 means the rate limit.
4. **SDK.**
   - Install: `pnpm add @spree/seller-sdk@npm:@cnt-ai/market-seller-sdk`.
   - Create the client with the key, using the real factory and option names from `packages/seller-sdk/src`.
   - Three calls: list products, create a product, list orders.
5. **MCP для AI-агента.**
   - The `claude mcp add` command from T10.
   - What tools exist (T10's table).
   - The agent only sees tools that the key's scopes allow.
6. **Безопасность.**
   - Keep the key on the server, never in browser code.
   - Use one key per integration.
   - Give it the smallest scopes.
   - Revoke it if it leaks.
7. **Для сотрудников маркетплейса.** One paragraph with a link to the staff MCP section of `deploy/connect-market/README.md`.

## Example (`examples/seller-sync`)

- `package.json`: `"type": "module"`, a dependency `"@spree/seller-sdk": "npm:@cnt-ai/market-seller-sdk@^<latest>"`. Use `npm view @cnt-ai/market-seller-sdk version`; if that fails because the package is not published yet, use `^6.0.700` and say so.
- `index.mjs`:
  - reads `CONNECT_MARKET_URL` (default `https://market.cnt.me`), `CONNECT_MARKET_KEY` and `CONNECT_MARKET_SELLER_ID`;
  - lists the first page of products and prints `id name status` per line;
  - exits with code 1 and a clear message when the key or seller id is missing.
- `README.md`: three lines on how to run it.

Do not run the example against production. Check syntax with `node --check index.mjs`.

## Checklist

- [ ] Guide covers keys, requests, SDK, MCP and security, in Russian, with real names and paths.
- [ ] Every command and field name in the guide was checked against the code.
- [ ] Example passes `node --check`, and reads secrets only from env.
- [ ] No brand words outside code.
