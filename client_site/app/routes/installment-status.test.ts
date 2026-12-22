import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import { loader } from '~/routes/installment-status'

const TOKEN = 'Ab3_'.repeat(11)

function get(cookie?: string) {
  const request = new Request('https://movlaev.test/installment/status', {
    headers: cookie ? { cookie } : {},
  })
  return { request, params: {}, context: {} } as unknown as Parameters<typeof loader>[0]
}

function marketplace(response: () => Response) {
  vi.stubGlobal(
    'fetch',
    vi.fn(async () => response()),
  )
}

describe('GET /installment/status', () => {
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

  it('answers 404 without the purchase cookie and asks the marketplace nothing', async () => {
    const fetchMock = vi.fn()
    vi.stubGlobal('fetch', fetchMock)
    const response = await loader(get())
    expect(response.status).toBe(404)
    expect(fetchMock).not.toHaveBeenCalled()
  })

  it('answers the state and the order number, never the token', async () => {
    marketplace(
      () =>
        new Response(
          JSON.stringify({
            data: { status: 'completed', order_number: 'R-1042', total: '100.00', currency: 'RUB' },
          }),
          { status: 200, headers: { 'content-type': 'application/json' } },
        ),
    )
    const response = await loader(get(`installment=${TOKEN}`))
    const text = await response.text()
    expect(response.status).toBe(200)
    expect(response.headers.get('cache-control')).toBe('no-store')
    expect(JSON.parse(text)).toEqual({
      status: 'completed',
      order_number: 'R-1042',
      total: '100.00',
      currency: 'RUB',
    })
    expect(text).not.toContain(TOKEN)
  })

  it('answers the QR address for the result page, and drops fields this site does not show', async () => {
    marketplace(
      () =>
        new Response(
          JSON.stringify({
            data: {
              status: 'finishing',
              order_number: null,
              total: null,
              currency: null,
              awaiting_customer: true,
              continue_url: 'https://pay.example.test/installment/1',
              qr_url: 'https://pay.example.test/qr/1',
              partner_note: 'not shown',
            },
          }),
          { status: 200, headers: { 'content-type': 'application/json' } },
        ),
    )
    const text = await (await loader(get(`installment=${TOKEN}`))).text()
    expect(JSON.parse(text).qr_url).toBe('https://pay.example.test/qr/1')
    expect(text).not.toContain('partner_note')
    expect(text).not.toContain(TOKEN)
  })

  it('answers the returned flag for a returned contract', async () => {
    marketplace(
      () =>
        new Response(
          JSON.stringify({
            data: { status: 'completed', order_number: 'R-1042', returned: true },
          }),
          { status: 200, headers: { 'content-type': 'application/json' } },
        ),
    )
    const text = await (await loader(get(`installment=${TOKEN}`))).text()
    expect(JSON.parse(text).returned).toBe(true)
  })

  it('answers 404 when the marketplace does not know the token', async () => {
    marketplace(
      () =>
        new Response(JSON.stringify({ error: { code: 'not_found' } }), {
          status: 404,
          headers: { 'content-type': 'application/json' },
        }),
    )
    expect((await loader(get(`installment=${TOKEN}`))).status).toBe(404)
  })
})
