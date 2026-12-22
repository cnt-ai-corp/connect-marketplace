import type { ActionFunctionArgs } from 'react-router'
import { installmentCalculator, readPreviewCode } from '~/lib/installment.server'
import {
  empty,
  jsonRefusal,
  parseItems,
  parseJsonObject,
  readBody,
} from '~/lib/json-request.server'
import { clientLimit, takeRateLimit } from '~/lib/rate-limit.server'

// Only POST asks for the calculator of the lines of this browser's cart. A GET answers 405.
export function loader() {
  return empty(405)
}

export async function action({ request }: ActionFunctionArgs) {
  if (request.method !== 'POST') return empty(405)
  const refused = jsonRefusal(request)
  if (refused) return refused

  const data = parseJsonObject(await readBody(request))
  const items = parseItems(data?.items)
  if (!items) return empty(400)

  const { key, limit } = clientLimit(request.headers)
  if (!takeRateLimit(`calculator:${key}`, limit)) return empty(429)

  const calculator = await installmentCalculator(items, readPreviewCode(request))
  // 503 tells the browser the options are unknown now: an empty list would read as «no installment».
  if (calculator === null) {
    return Response.json(
      { error: 'unavailable' },
      { status: 503, headers: { 'Cache-Control': 'no-store' } },
    )
  }
  return Response.json(
    { valid_until: calculator.validUntil, options: calculator.options },
    { headers: { 'Cache-Control': 'no-store' } },
  )
}
