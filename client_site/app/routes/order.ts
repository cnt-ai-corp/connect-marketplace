import type { ActionFunctionArgs } from 'react-router'
import {
  empty,
  jsonRefusal,
  parseItems,
  parseJsonObject,
  readBody,
} from '~/lib/json-request.server'
import { isMarketplaceRefusal, type OrderInput, submitOrder } from '~/lib/order.server'
import { clientLimit, takeRateLimit } from '~/lib/rate-limit.server'

const REFERENCE = /^M-[2-9A-Z]{6}$/

// Only the fields the marketplace needs leave the site: anything else in the body is dropped.
function parseOrder(text: string | null): OrderInput | null {
  const data = parseJsonObject(text)
  if (!data) return null
  const { reference, messenger, items } = data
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
  const refused = jsonRefusal(request)
  if (refused) return refused

  const order = parseOrder(await readBody(request))
  if (!order) return empty(400)

  const { key, limit } = clientLimit(request.headers)
  if (!takeRateLimit(key, limit)) return empty(429)

  let outcome: Awaited<ReturnType<typeof submitOrder>>
  try {
    outcome = await submitOrder(order)
  } catch (error) {
    return empty(isMarketplaceRefusal(error) ? 422 : 502)
  }
  return empty(outcome === 'placed' ? 204 : 202)
}
