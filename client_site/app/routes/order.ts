import type { ActionFunctionArgs } from 'react-router'
import { type OrderInput, type OrderItem, submitOrder } from '~/lib/order.server'
import { clientLimit, takeRateLimit } from '~/lib/rate-limit.server'

const MAX_BODY_BYTES = 20 * 1024
const MAX_LINES = 50
const MAX_QUANTITY = 99
const MAX_VARIANT_ID_LENGTH = 100
const REFERENCE = /^M-[2-9A-Z]{6}$/

function empty(status: number): Response {
  return new Response(null, { status })
}

function mediaType(header: string | null): string {
  return (header ?? '').split(';')[0].trim().toLowerCase()
}

// Reads at most MAX_BODY_BYTES; null when the body is larger.
async function readBody(request: Request): Promise<string | null> {
  if (!request.body) return ''
  const reader = request.body.getReader()
  const chunks: Uint8Array[] = []
  let size = 0
  for (;;) {
    const { done, value } = await reader.read()
    if (done) break
    size += value.byteLength
    if (size > MAX_BODY_BYTES) {
      await reader.cancel()
      return null
    }
    chunks.push(value)
  }
  return new TextDecoder().decode(Buffer.concat(chunks))
}

function parseItems(value: unknown): OrderItem[] | null {
  if (!Array.isArray(value) || value.length < 1 || value.length > MAX_LINES) return null
  const items: OrderItem[] = []
  for (const entry of value) {
    if (typeof entry !== 'object' || entry === null) return null
    const { variant_id: variantId, quantity } = entry as Record<string, unknown>
    if (typeof variantId !== 'string' || variantId.length === 0) return null
    if (variantId.length > MAX_VARIANT_ID_LENGTH) return null
    if (typeof quantity !== 'number' || !Number.isInteger(quantity)) return null
    if (quantity < 1 || quantity > MAX_QUANTITY) return null
    items.push({ variant_id: variantId, quantity })
  }
  return items
}

// Only the fields the marketplace needs leave the site: anything else in the body is dropped.
function parseOrder(text: string | null): OrderInput | null {
  if (text === null) return null
  let data: unknown
  try {
    data = JSON.parse(text)
  } catch {
    return null
  }
  if (typeof data !== 'object' || data === null) return null
  const { reference, messenger, items } = data as Record<string, unknown>
  if (typeof reference !== 'string' || !REFERENCE.test(reference)) return null
  if (messenger !== 'whatsapp' && messenger !== 'telegram') return null
  const parsed = parseItems(items)
  if (!parsed) return null
  return { reference, messenger, items: parsed }
}

// Without a loader React Router answers a GET with 400; the order is only ever sent by POST.
export function loader() {
  return empty(405)
}

export async function action({ request }: ActionFunctionArgs) {
  if (request.method !== 'POST') return empty(405)
  if (request.headers.get('sec-fetch-site') !== 'same-origin') return empty(403)
  if (mediaType(request.headers.get('content-type')) !== 'application/json') return empty(400)

  const order = parseOrder(await readBody(request))
  if (!order) return empty(400)

  const { key, limit } = clientLimit(request.headers)
  if (!takeRateLimit(key, limit)) return empty(429)

  try {
    await submitOrder(order)
  } catch {
    return empty(502)
  }
  return empty(204)
}
