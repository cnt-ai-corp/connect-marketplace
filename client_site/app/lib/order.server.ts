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

interface OrderResponse {
  data?: { number?: unknown }
}

const orderStore = defineStoreExtension('connectOrders', ({ request }) => ({
  create: (body: OrderInput) =>
    request<OrderResponse | undefined>('POST', '/connect/orders', { body }),
}))

function field(error: unknown, name: string): unknown {
  return typeof error === 'object' && error !== null
    ? (error as Record<string, unknown>)[name]
    : undefined
}

// Throws when the marketplace refuses the order or cannot be reached.
// 'placed' means the order number exists; 'pending' means the marketplace is still creating it.
export async function submitOrder(order: OrderInput): Promise<'placed' | 'pending'> {
  const market = marketEnv()
  try {
    const response = await storeClient(market).extend(orderStore).connectOrders.create(order)
    const number = response?.data?.number
    return typeof number === 'string' && number !== '' ? 'placed' : 'pending'
  } catch (error) {
    console.error('The marketplace did not accept the order', {
      reference: order.reference,
      status: field(error, 'status') ?? 'network',
      code: field(error, 'code') ?? 'unknown',
    })
    throw error
  }
}

export function isMarketplaceRefusal(error: unknown): boolean {
  return field(error, 'status') === 422
}
