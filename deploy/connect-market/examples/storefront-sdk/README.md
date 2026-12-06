# Storefront SDK example

Two small Node scripts that show the store SDK at work. Node 20 or newer.

1. Product list and cart: `CONNECT_MARKET_PUBLISHABLE_KEY=pk_... npm run products`
2. Webhook receiver on port 8787: `CONNECT_MARKET_WEBHOOK_SECRET=... npm run webhook`

Set `CONNECT_MARKET_URL` to use another server. It defaults to `https://market.cnt.me`. Run `npm install` once first.
