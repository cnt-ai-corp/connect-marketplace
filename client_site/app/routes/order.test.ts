import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import { action, loader } from '~/routes/order'

type Args = Parameters<typeof action>[0]

const REF = 'M-A2B3C4'
const ORDER = {
  reference: REF,
  messenger: 'whatsapp',
  items: [{ variant_id: 'var_1', quantity: 2 }],
}

let nextAddress = 1

function post(body: unknown, headers: Record<string, string> = {}, method = 'POST'): Args {
  // Each test gets its own visitor address, so the shared rate limit never leaks between tests.
  nextAddress += 1
  const request = new Request('https://movlaev.test/order', {
    method,
    headers: {
      'content-type': 'application/json',
      'sec-fetch-site': 'same-origin',
      'x-forwarded-for': `198.51.100.${nextAddress}`,
      ...headers,
    },
    body: method === 'GET' ? undefined : typeof body === 'string' ? body : JSON.stringify(body),
  })
  return { request, params: {}, context: {} } as unknown as Args
}

function placed(): Response {
  return new Response(JSON.stringify({ data: { number: 'R123456' } }), {
    status: 201,
    headers: { 'content-type': 'application/json' },
  })
}

function stubMarketplace(response: () => Response) {
  const fetchMock = vi.fn(async () => response())
  vi.stubGlobal('fetch', fetchMock)
  return fetchMock
}

describe('POST /order', () => {
  beforeEach(() => {
    vi.stubEnv('MARKET_API_URL', 'https://market.test')
    vi.stubEnv('MARKET_PUBLISHABLE_KEY', 'pk_test')
    vi.stubEnv('MARKET_SELLER_ID', 'sel_test')
  })

  afterEach(() => {
    vi.unstubAllEnvs()
    vi.unstubAllGlobals()
    vi.restoreAllMocks()
  })

  it('sends only the reference, messenger, variant ids and quantities to the marketplace', async () => {
    const fetchMock = stubMarketplace(placed)
    const body = {
      ...ORDER,
      items: [{ variant_id: 'var_1', quantity: 2, price: 1 }],
      secret: 'x',
    }

    const response = await action(post(body))

    expect(response.status).toBe(204)
    const [url, init] = fetchMock.mock.calls[0] as unknown as [string, RequestInit]
    expect(url).toBe('https://market.test/api/v3/store/connect/orders')
    expect(JSON.parse(String(init.body))).toEqual(ORDER)
  })

  it('answers 403 for a request from another site without calling the marketplace', async () => {
    const fetchMock = stubMarketplace(() => new Response(null, { status: 202 }))
    const response = await action(post(ORDER, { 'sec-fetch-site': 'cross-site' }))
    expect(response.status).toBe(403)
    expect(fetchMock).not.toHaveBeenCalled()
  })

  it('answers 400 when the content type is not JSON', async () => {
    stubMarketplace(() => new Response(null, { status: 202 }))
    const response = await action(post(ORDER, { 'content-type': 'text/plain' }))
    expect(response.status).toBe(400)
  })

  it.each([
    ['a reference with another prefix', { ...ORDER, reference: 'X-A2B3C4' }],
    ['a reference with a forbidden letter', { ...ORDER, reference: 'M-A2B3C0' }],
    ['an unknown messenger', { ...ORDER, messenger: 'sms' }],
    ['no lines', { ...ORDER, items: [] }],
    [
      'more than 50 lines',
      {
        ...ORDER,
        items: Array.from({ length: 51 }, (_, i) => ({ variant_id: `v${i}`, quantity: 1 })),
      },
    ],
    ['quantity 100', { ...ORDER, items: [{ variant_id: 'var_1', quantity: 100 }] }],
    ['quantity as text', { ...ORDER, items: [{ variant_id: 'var_1', quantity: '2' }] }],
    ['a missing variant id', { ...ORDER, items: [{ quantity: 1 }] }],
    ['broken JSON', '{"reference":'],
  ])('answers 400 for %s', async (_, body) => {
    const fetchMock = stubMarketplace(() => new Response(null, { status: 202 }))
    const response = await action(post(body))
    expect(response.status).toBe(400)
    expect(fetchMock).not.toHaveBeenCalled()
  })

  it('answers 400 for a body larger than 20 KB', async () => {
    stubMarketplace(() => new Response(null, { status: 202 }))
    const padding = 'a'.repeat(21 * 1024)
    const response = await action(post({ ...ORDER, padding }))
    expect(response.status).toBe(400)
  })

  it('answers 405 to GET', async () => {
    expect(loader().status).toBe(405)
    expect((await action(post(undefined, {}, 'GET'))).status).toBe(405)
  })

  it('answers 429 to the eleventh order from one address within a minute', async () => {
    stubMarketplace(placed)
    const args = post(ORDER)
    const address = args.request.headers.get('x-forwarded-for')
    const statuses: number[] = []
    for (let i = 0; i < 11; i++) {
      const copy = new Request(args.request.url, {
        method: 'POST',
        headers: args.request.headers,
        body: JSON.stringify(ORDER),
      })
      statuses.push((await action({ ...args, request: copy } as Args)).status)
    }
    expect(address).toBeTruthy()
    expect(statuses.slice(0, 10).every((status) => status === 204)).toBe(true)
    expect(statuses[10]).toBe(429)
  })

  it('answers 204 when the marketplace returns the order number', async () => {
    stubMarketplace(placed)
    expect((await action(post(ORDER))).status).toBe(204)
  })

  it('answers 202 when the marketplace accepted the order but has no number yet', async () => {
    stubMarketplace(() => new Response(null, { status: 202 }))
    expect((await action(post(ORDER))).status).toBe(202)
  })

  it('answers 422 when the marketplace refuses the order for good, and logs no body or key', async () => {
    const errorLog = vi.spyOn(console, 'error').mockImplementation(() => {})
    stubMarketplace(
      () =>
        new Response(JSON.stringify({ error: { code: 'variant_not_found', message: 'nope' } }), {
          status: 422,
          headers: { 'content-type': 'application/json' },
        }),
    )

    const response = await action(post(ORDER))

    expect(response.status).toBe(422)
    expect(errorLog).toHaveBeenCalledWith(expect.any(String), {
      reference: REF,
      status: 422,
      code: 'variant_not_found',
    })
  })

  it('answers 502 when the marketplace fails with a server error', async () => {
    vi.spyOn(console, 'error').mockImplementation(() => {})
    stubMarketplace(
      () =>
        new Response(JSON.stringify({ error: { code: 'internal', message: 'boom' } }), {
          status: 500,
          headers: { 'content-type': 'application/json' },
        }),
    )
    expect((await action(post(ORDER))).status).toBe(502)
  })

  it('answers 502 when the connection to the marketplace drops', async () => {
    vi.spyOn(console, 'error').mockImplementation(() => {})
    vi.stubGlobal(
      'fetch',
      vi.fn(async () => {
        throw new TypeError('fetch failed')
      }),
    )
    expect((await action(post(ORDER))).status).toBe(502)
  })

  it('answers 502 when the marketplace is not configured', async () => {
    vi.stubEnv('MARKET_API_URL', '')
    vi.stubEnv('MARKET_PUBLISHABLE_KEY', '')
    vi.stubEnv('MARKET_SELLER_ID', '')
    vi.spyOn(console, 'error').mockImplementation(() => {})
    const response = await action(post(ORDER))
    expect(response.status).toBe(502)
  })
})
