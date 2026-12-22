import type { ActionFunctionArgs } from 'react-router'
import { installmentPrograms, readPreviewCode } from '~/lib/installment.server'
import {
  empty,
  jsonRefusal,
  parseItems,
  parseJsonObject,
  readBody,
} from '~/lib/json-request.server'
import { clientLimit, takeRateLimit } from '~/lib/rate-limit.server'

// Only POST lists the programmes for the lines of this browser's cart. A GET answers 405.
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
  if (!takeRateLimit(`programs:${key}`, limit)) return empty(429)

  const programs = await installmentPrograms(items, readPreviewCode(request))
  // 503 tells the browser the list is unknown now, so it can ask again: an empty list would read as «no installment».
  if (programs === null) {
    return Response.json(
      { error: 'unavailable' },
      { status: 503, headers: { 'Cache-Control': 'no-store' } },
    )
  }
  return Response.json({ programs }, { headers: { 'Cache-Control': 'no-store' } })
}
