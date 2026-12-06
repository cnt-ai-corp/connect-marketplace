// Lists five products, creates a cart and adds the first in-stock variant.
import { createClient } from '@spree/sdk'

const baseUrl = process.env.CONNECT_MARKET_URL || 'https://market.cnt.me'
const publishableKey = process.env.CONNECT_MARKET_PUBLISHABLE_KEY

if (!publishableKey) {
  console.error('Set CONNECT_MARKET_PUBLISHABLE_KEY (a pk_ key from Connect Market staff).')
  process.exit(1)
}

const client = createClient({
  baseUrl,
  publishableKey,
  locale: 'ru',
  currency: 'RUB',
  country: 'RU',
})

const { data: products } = await client.products.list({ limit: 5, expand: ['variants'] })
for (const product of products) {
  console.log(product.id, product.name, product.price?.amount)
}

const first = products[0]
if (!first) {
  console.log('The store has no products.')
  process.exit(0)
}

const variant = (first.variants ?? []).find((v) => v.in_stock !== false) ?? null
if (!variant) {
  console.log(`No variant of ${first.name} is in stock.`)
  process.exit(0)
}

// A guest cart. Keep `token` on your server: it authorizes every later call on this cart.
const cart = await client.carts.create()
const withItem = await client.carts.items.create(
  cart.id,
  { variant_id: variant.id, quantity: 1 },
  { spreeToken: cart.token },
)

console.log('Cart', withItem.id, 'total', withItem.total)
