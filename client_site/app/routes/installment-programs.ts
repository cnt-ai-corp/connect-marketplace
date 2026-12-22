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

// Lists the programmes for the lines of this browser's cart. Any failure answers with none.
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
  return Response.json({ programs }, { headers: { 'Cache-Control': 'no-store' } })
}
