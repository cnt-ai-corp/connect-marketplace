import { defineStoreExtension } from '@spree/sdk'
import { marketEnv, storeClient } from '~/lib/catalog.server'

export interface OrderItem {
  variant_id: string
  quantity: number
}

export interface OrderInput {
  reference: string
  messenger: 'whatsapp' | 'telegram'
  items: OrderItem[]
}

const orderStore = defineStoreExtension('connectOrders', ({ request }) => ({
  create: (body: OrderInput) => request<unknown>('POST', '/connect/orders', { body }),
}))

function field(error: unknown, name: string): unknown {
  return typeof error === 'object' && error !== null
    ? (error as Record<string, unknown>)[name]
    : undefined
}

// Throws when the marketplace refuses the order or cannot be reached.
export async function submitOrder(order: OrderInput): Promise<void> {
  const market = marketEnv()
  try {
    await storeClient(market).extend(orderStore).connectOrders.create(order)
  } catch (error) {
    console.error('The marketplace did not accept the order', {
      reference: order.reference,
      status: field(error, 'status') ?? 'network',
      code: field(error, 'code') ?? 'unknown',
    })
    throw error
  }
}
