import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import { toPrograms } from '~/lib/installment-view'
import { action } from '~/routes/installment-programs'

type Args = Parameters<typeof action>[0]

let nextAddress = 1

function post(body: unknown, headers: Record<string, string> = {}): Args {
  nextAddress += 1
  const request = new Request('https://movlaev.test/installment/programs', {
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

const PROGRAM = {
  program: 'bnpl',
  title: 'Рассрочка без наценки',
  subtitle: '4 платежа',
  example: {
    plan_title: 'План 4',
    down_payment: 600000,
    markup: 0,
    total_amount: 2400000,
    schedule: [{ n: 1, due_date: '2026-01-01', amount: 600000 }],
  },
}

describe('POST /installment/programs', () => {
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

  it('answers the programmes the marketplace offers, with no-store', async () => {
    const fetchMock = vi.fn(
      async () =>
        new Response(JSON.stringify({ data: [PROGRAM] }), {
          status: 200,
          headers: { 'content-type': 'application/json' },
        }),
    )
    vi.stubGlobal('fetch', fetchMock)
    const response = await action(post(ITEMS))
    expect(response.status).toBe(200)
    expect(response.headers.get('cache-control')).toBe('no-store')
    const body = (await response.json()) as { programs: Array<{ program: string }> }
    expect(body.programs.map((item) => item.program)).toEqual(['bnpl'])
    // The browser converts this answer with the same converter the form uses: it must not be dropped.
    expect(toPrograms(body.programs)).toHaveLength(1)
    const [url, init] = fetchMock.mock.calls[0] as unknown as [string, RequestInit]
    expect(url).toBe('https://market.test/api/v3/store/connect/installments/programs')
    expect(JSON.parse(String(init.body))).toEqual(ITEMS)
  })

  it('answers 503 with no-store when the marketplace fails', async () => {
    vi.stubGlobal(
      'fetch',
      vi.fn(async () => {
        throw new TypeError('fetch failed')
      }),
    )
    const response = await action(post(ITEMS))
    expect(response.status).toBe(503)
    expect(response.headers.get('cache-control')).toBe('no-store')
    expect(await response.json()).toEqual({ error: 'unavailable' })
  })

  it('answers 503 when the marketplace answers 503', async () => {
    vi.stubGlobal(
      'fetch',
      vi.fn(async () => new Response('down', { status: 503 })),
    )
    const response = await action(post(ITEMS))
    expect(response.status).toBe(503)
    expect(await response.json()).toEqual({ error: 'unavailable' })
  })

  it('answers an empty list, not 503, when the marketplace has no programmes', async () => {
    vi.stubGlobal(
      'fetch',
      vi.fn(
        async () =>
          new Response(JSON.stringify({ data: [] }), {
            status: 200,
            headers: { 'content-type': 'application/json' },
          }),
      ),
    )
    const response = await action(post(ITEMS))
    expect(response.status).toBe(200)
    expect(await response.json()).toEqual({ programs: [] })
  })

  it('answers 503 when the marketplace is slower than 4 seconds', async () => {
    vi.useFakeTimers()
    vi.stubGlobal(
      'fetch',
      vi.fn(() => new Promise<Response>(() => {})),
    )
    const pending = action(post(ITEMS))
    await vi.advanceTimersByTimeAsync(4_000)
    const response = await pending
    expect(response.status).toBe(503)
    expect(await response.json()).toEqual({ error: 'unavailable' })
  })

  it('answers 400 for a body without lines and makes no marketplace call', async () => {
    const fetchMock = vi.fn()
    vi.stubGlobal('fetch', fetchMock)
    expect((await action(post({ items: [] }))).status).toBe(400)
    expect(fetchMock).not.toHaveBeenCalled()
  })

  it('answers 403 for another site', async () => {
    const fetchMock = vi.fn()
    vi.stubGlobal('fetch', fetchMock)
    expect((await action(post(ITEMS, { 'sec-fetch-site': 'cross-site' }))).status).toBe(403)
    expect(fetchMock).not.toHaveBeenCalled()
  })
})
