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

// The keys of earlier attempts for a changed cart. Missing means none; anything but a short list of keys is refused.
function parseReplaces(value: unknown): string[] | null {
  if (value === undefined) return []
  if (!Array.isArray(value) || value.length > 10) return null
  return value.every((item) => typeof item === 'string' && UUID.test(item)) ? value : null
}

// Only the fields the marketplace needs leave the site; the consent flag stays here.
function parseStart(text: string | null): InstallmentStart | null {
  const data = parseJsonObject(text)
  if (!data) return null
  const { key, items, contact, consent, program, replaces } = data
  if (typeof key !== 'string' || !UUID.test(key)) return null
  const lines = parseItems(items)
  if (!lines) return null
  const previous = parseReplaces(replaces)
  if (!previous) return null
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
    replaces: previous,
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
  if (!isInstallmentToken(started.token)) return json({ error: 'bad_redirect' }, 502)

  const cookie = { 'Set-Cookie': installmentCookie(started.token) }
  // A contract already paid has no payment page to go to: the result page reads it from the cookie.
  if (started.status === 'completed')
    return json({ redirectUrl: '/installment/result' }, 200, cookie)
  if (!isSecureUrl(started.redirectUrl)) return json({ error: 'bad_redirect' }, 502)

  // The browser only learns that a QR code exists; the address stays on the server.
  return json(
    { redirectUrl: started.redirectUrl, ...(started.qr ? { qr: true } : {}) },
    200,
    cookie,
  )
}
