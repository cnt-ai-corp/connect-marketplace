import type { ActionFunctionArgs } from 'react-router'
import {
  type InstallmentStart,
  installmentCookie,
  isInstallmentToken,
  isSecureUrl,
  readPreviewCode,
  type StartResult,
  startInstallment,
} from '~/lib/installment.server'
import { checkContact } from '~/lib/installment-form'
import {
  empty,
  jsonRefusal,
  parseItems,
  parseJsonObject,
  readBody,
} from '~/lib/json-request.server'
import { clientLimit, takeRateLimit } from '~/lib/rate-limit.server'

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i

const NO_STORE = { 'Cache-Control': 'no-store' }

function json(body: unknown, status: number, headers: Record<string, string> = {}): Response {
  return Response.json(body, { status, headers: { ...NO_STORE, ...headers } })
}

// Only the fields the marketplace needs leave the site; the consent flag stays here.
function parseStart(text: string | null): InstallmentStart | null {
  const data = parseJsonObject(text)
  if (!data) return null
  const { key, items, contact, consent, program } = data
  if (typeof key !== 'string' || !UUID.test(key)) return null
  const lines = parseItems(items)
  if (!lines) return null
  // The programme is optional: a missing one is sent as none, an unknown code is refused.
  if (program !== undefined && program !== 'bnpl' && program !== 'murabaha') return null
  if (typeof contact !== 'object' || contact === null) return null
  const fields = contact as Record<string, unknown>
  const checked = checkContact({
    name: fields.name,
    phone: fields.phone,
    address: fields.address,
    comment: fields.comment,
    consent,
  })
  if (!checked.ok) return null
  return {
    key,
    items: lines,
    contact: checked.contact,
    program: program === 'bnpl' || program === 'murabaha' ? program : undefined,
  }
}

// Starts an installment for this browser. The token goes into an HttpOnly cookie, never into the answer.
export function loader() {
  return empty(405)
}

export async function action({ request }: ActionFunctionArgs) {
  if (request.method !== 'POST') return empty(405)
  const refused = jsonRefusal(request)
  if (refused) return refused

  const input = parseStart(await readBody(request))
  if (!input) return empty(400)

  const { key, limit } = clientLimit(request.headers)
  if (!takeRateLimit(`installment:${key}`, limit)) return empty(429)

  let started: StartResult
  try {
    started = await startInstallment(input, readPreviewCode(request))
  } catch (error) {
    const status = (error as { status?: unknown } | null)?.status
    console.error('The marketplace did not start the installment', {
      status: typeof status === 'number' ? status : 'network',
    })
    return status === 422 ? json({ error: 'refused' }, 422) : json({ error: 'unavailable' }, 503)
  }

  if (started.kind === 'pending') return json({ error: 'pending' }, 202)
  if (!isSecureUrl(started.redirectUrl) || !isInstallmentToken(started.token)) {
    return json({ error: 'bad_redirect' }, 502)
  }

  return json({ redirectUrl: started.redirectUrl }, 200, {
    'Set-Cookie': installmentCookie(started.token),
  })
}
