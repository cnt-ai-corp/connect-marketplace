// Read-only check of the admin SDK: prints the 5 newest placed orders and the
// 5 variants with the lowest stock. It writes nothing.

import { createAdminClient, SpreeError } from '@spree/admin-sdk'

const baseUrl = process.env.CONNECT_MARKET_URL
const secretKey = process.env.CONNECT_MARKET_SECRET_KEY

if (!baseUrl || !secretKey) {
  console.error('Set CONNECT_MARKET_URL and CONNECT_MARKET_SECRET_KEY before running this script.')
  process.exit(1)
}

const client = createAdminClient({ baseUrl, secretKey })

try {
  // Drafts have no completed_at, so this filter keeps only placed orders.
  const { data: orders } = await client.orders.list({
    completed_at_not_null: true,
    sort: '-completed_at',
    limit: 5,
  })

  console.log('Newest orders (number, status, total):')
  for (const order of orders) {
    console.log(`  ${order.number}\t${order.status}\t${order.total} ${order.currency}`)
  }

  const { data: stockLevels } = await client.stockLevels.list({
    sort: 'count_on_hand',
    limit: 5,
  })

  console.log('Lowest stock (sku, variant, location, on hand):')
  for (const level of stockLevels) {
    console.log(
      `  ${level.variant_sku ?? '-'}\t${level.variant_name ?? '-'}\t${level.stock_location_name ?? '-'}\t${level.count_on_hand}`,
    )
  }
} catch (error) {
  if (error instanceof SpreeError) {
    console.error(`Request failed: HTTP ${error.status}, code ${error.code}`)
  } else {
    console.error('Request failed:', error.message)
  }
  process.exit(1)
}
