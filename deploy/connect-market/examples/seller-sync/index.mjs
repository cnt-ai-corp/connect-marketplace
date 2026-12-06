import { createSellerClient, SpreeError } from '@spree/seller-sdk'

const baseUrl = process.env.CONNECT_MARKET_URL || 'https://market.cnt.me'
const key = process.env.CONNECT_MARKET_KEY
const sellerId = process.env.CONNECT_MARKET_SELLER_ID

if (!key || !sellerId) {
  console.error('Set CONNECT_MARKET_KEY and CONNECT_MARKET_SELLER_ID before you run this script.')
  process.exit(1)
}

const client = createSellerClient({ baseUrl, jwtToken: key, sellerId })

try {
  const { data: products } = await client.products.list({ limit: 25 })
  for (const product of products) {
    console.log(product.id, product.name, product.status)
  }
} catch (error) {
  const status = error instanceof SpreeError ? error.status : 'network'
  console.error(`Request failed (${status}): ${error.message}`)
  process.exit(1)
}
