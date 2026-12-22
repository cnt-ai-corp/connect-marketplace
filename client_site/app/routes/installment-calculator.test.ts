import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import { action, loader } from '~/routes/installment-calculator'

type Args = Parameters<typeof action>[0]

let nextAddress = 1

function post(body: unknown, headers: Record<string, string> = {}): Args {
  nextAddress += 1
  const request = new Request('https://movlaev.test/installment/calculator', {
    method: 'POST',
    headers: {
      'content-type': 'application/json',
      'sec-fetch-site': 'same-origin',
      'x-forwarded-for': `198.51.100.${nextAddress}`,
      ...headers,
    },
    body: typeof body === 'string' ? body : JSON.stringify(body),
  })
  return { request, params: {}, context: {} } as unknown as Args
}

const ITEMS = { items: [{ variant_id: 'var_1', quantity: 1 }] }

const OPTION = {
  program: 'bnpl',
  title: 'Рассрочка без наценки',
  down_payment: 600000,
  installments: 3,
  interval: 'month',
  regular_payment: 600000,
  markup: 0,
  total_amount: 2400000,
}

describe('/installment/calculator route', () => {
  beforeEach(() => {
    vi.stubEnv('MARKET_API_URL', 'https://market.test')
    vi.stubEnv('MARKET_PUBLISHABLE_KEY', 'pk_test')
    vi.stubEnv('MARKET_SELLER_ID', 'sel_test')
    vi.spyOn(console, 'error').mockImplementation(() => {})
  })

  afterEach(() => {
    vi.useRealTimers()
    vi.unstubAllEnvs()
    vi.unstubAllGlobals()
    vi.restoreAllMocks()
  })

  it('answers 405 for a GET', async () => {
    const response = loader()
    expect(response.status).toBe(405)
  })

  it('answers the options and their validity time, with no-store', async () => {
    const fetchMock = vi.fn(
      async () =>
        new Response(
          JSON.stringify({ data: { valid_until: '2027-01-10T10:05:00Z', options: [OPTION] } }),
          { status: 200, headers: { 'content-type': 'application/json' } },
        ),
    )
    vi.stubGlobal('fetch', fetchMock)
    const response = await action(post(ITEMS))
    expect(response.status).toBe(200)
    expect(response.headers.get('cache-control')).toBe('no-store')
    expect(await response.json()).toEqual({
      valid_until: '2027-01-10T10:05:00Z',
      options: [OPTION],
    })
    const [url, init] = fetchMock.mock.calls[0] as unknown as [string, RequestInit]
    expect(url).toBe('https://market.test/api/v3/store/connect/installments/calculator')
    expect(JSON.parse(String(init.body))).toEqual(ITEMS)
  })

  it('answers 503 when the marketplace fails', async () => {
    vi.stubGlobal(
      'fetch',
      vi.fn(async () => new Response('down', { status: 503 })),
    )
    const response = await action(post(ITEMS))
    expect(response.status).toBe(503)
    expect(await response.json()).toEqual({ error: 'unavailable' })
  })

  it('answers 400 for wrong lines and makes no marketplace call', async () => {
    const fetchMock = vi.fn()
    vi.stubGlobal('fetch', fetchMock)
    expect((await action(post({ items: [] }))).status).toBe(400)
    expect((await action(post('{not json'))).status).toBe(400)
    expect(fetchMock).not.toHaveBeenCalled()
  })

  it('answers 403 for another site', async () => {
    const fetchMock = vi.fn()
    vi.stubGlobal('fetch', fetchMock)
    expect((await action(post(ITEMS, { 'sec-fetch-site': 'cross-site' }))).status).toBe(403)
    expect(fetchMock).not.toHaveBeenCalled()
  })
})
