import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import { action } from '~/routes/installment-start'

type Args = Parameters<typeof action>[0]

const KEY = '1b9d6bcd-bbfd-4b2d-9b5d-ab8dfbbd4bed'
const TOKEN = 'Ab3_'.repeat(11)
const PREVIEW = 'p'.repeat(24)
const OLD_KEY = '2c9d6bcd-bbfd-4b2d-9b5d-ab8dfbbd4bec'
const OTHER_KEY = '3d8e6bcd-bbfd-4b2d-9b5d-ab8dfbbd4bfd'
const uuidOf = (index: number) => `00000000-0000-4000-8000-${String(index).padStart(12, '0')}`
const REDIRECT = 'https://gateway.test/pay/abc'
const BODY = {
  key: KEY,
  items: [{ variant_id: 'var_1', quantity: 2 }],
  contact: {
    name: 'Анна Петрова',
    phone: '+7 (999) 000-00-00',
    address: 'Москва, Тверская 1',
    comment: '',
  },
  consent: true,
}

let nextAddress = 1

function post(body: unknown, headers: Record<string, string> = {}): Args {
  nextAddress += 1
  const request = new Request('https://movlaev.test/installment/start', {
    method: 'POST',
    headers: {
      'content-type': 'application/json',
      'sec-fetch-site': 'same-origin',
      'x-forwarded-for': `203.0.113.${nextAddress}`,
      ...headers,
    },
    body: typeof body === 'string' ? body : JSON.stringify(body),
  })
  return { request, params: {}, context: {} } as unknown as Args
}

function marketplace(response: () => Response) {
  const fetchMock = vi.fn(async () => response())
  vi.stubGlobal('fetch', fetchMock)
  return fetchMock
}

const created = (redirectUrl = REDIRECT) =>
  new Response(
    JSON.stringify({
      data: { token: TOKEN, redirect_url: redirectUrl, total: '100.00', currency: 'RUB' },
    }),
    {
      status: 201,
      headers: { 'content-type': 'application/json' },
    },
  )

describe('POST /installment/start', () => {
  beforeEach(() => {
    vi.stubEnv('MARKET_API_URL', 'https://market.test')
    vi.stubEnv('MARKET_PUBLISHABLE_KEY', 'pk_test')
    vi.stubEnv('MARKET_SELLER_ID', 'sel_test')
    vi.spyOn(console, 'error').mockImplementation(() => {})
  })

  afterEach(() => {
    vi.unstubAllEnvs()
    vi.unstubAllGlobals()
    vi.restoreAllMocks()
  })

  it('sends only the key, lines and contact to the marketplace', async () => {
    const fetchMock = marketplace(created)
    const response = await action(
      post({ ...BODY, items: [{ variant_id: 'var_1', quantity: 2, price: 1 }] }),
    )
    expect(response.status).toBe(200)
    const [url, init] = fetchMock.mock.calls[0] as unknown as [string, RequestInit]
    expect(url).toBe('https://market.test/api/v3/store/connect/installments')
    expect(JSON.parse(String(init.body))).toEqual({
      key: KEY,
      items: [{ variant_id: 'var_1', quantity: 2 }],
      contact: {
        name: 'Анна Петрова',
        phone: '+79990000000',
        address: 'Москва, Тверская 1',
        comment: '',
      },
      replaces: [],
    })
  })

  it('does not forward any amount, price, markup or fee the browser sends', async () => {
    const MONEY = {
      amount: 1,
      total: 1,
      total_amount: 1,
      price: 1,
      sum: 1,
      markup: 0,
      commission: 0,
      fee: 0,
    }
    const fetchMock = marketplace(created)
    await action(
      post({
        ...BODY,
        ...MONEY,
        items: [{ variant_id: 'var_1', quantity: 2, ...MONEY }],
        contact: { ...BODY.contact, ...MONEY },
      }),
    )
    const [, init] = fetchMock.mock.calls[0] as unknown as [string, RequestInit]
    expect(JSON.parse(String(init.body))).toEqual({
      key: KEY,
      items: [{ variant_id: 'var_1', quantity: 2 }],
      contact: {
        name: 'Анна Петрова',
        phone: '+79990000000',
        address: 'Москва, Тверская 1',
        comment: '',
      },
      replaces: [],
    })
  })

  it('says a QR code exists for a secure QR address, and never sends the address', async () => {
    const qrUrl = 'https://gateway.test/qr/abc'
    marketplace(() =>
      Response.json({
        data: {
          token: TOKEN,
          redirect_url: REDIRECT,
          status: 'open',
          qr_url: qrUrl,
        },
      }),
    )
    const text = await (await action(post(BODY))).text()

    expect(JSON.parse(text)).toEqual({ redirectUrl: REDIRECT, qr: true })
    expect(text).not.toContain(qrUrl)
    expect(text).not.toContain('/qr/abc')
  })

  it.each([
    ['a null address', null],
    ['no address', undefined],
    ['an http address', 'http://gateway.test/qr/abc'],
  ])('leaves the QR flag out for %s', async (_, qrUrl) => {
    marketplace(() =>
      Response.json({ data: { token: TOKEN, redirect_url: REDIRECT, qr_url: qrUrl } }),
    )
    const text = await (await action(post(BODY))).text()

    expect(JSON.parse(text)).toEqual({ redirectUrl: REDIRECT })
    expect(text).not.toContain('qr')
  })

  it('answers with the redirect only, and puts the token in an HttpOnly cookie', async () => {
    marketplace(created)
    const response = await action(post(BODY))
    const text = await response.text()

    expect(JSON.parse(text)).toEqual({ redirectUrl: REDIRECT })
    expect(text).not.toContain(TOKEN)
    expect(response.headers.get('location')).toBeNull()
    expect(response.headers.get('set-cookie')).toBe(
      `installment=${TOKEN}; HttpOnly; Secure; SameSite=Lax; Path=/installment; Max-Age=1209600`,
    )
    expect(response.headers.get('cache-control')).toBe('no-store')
  })

  it('answers 403 for a request from another site without calling the marketplace', async () => {
    const fetchMock = marketplace(created)
    const response = await action(post(BODY, { 'sec-fetch-site': 'cross-site' }))
    expect(response.status).toBe(403)
    expect(fetchMock).not.toHaveBeenCalled()
  })

  it('answers 400 when the content type is not JSON', async () => {
    marketplace(created)
    expect((await action(post(BODY, { 'content-type': 'text/plain' }))).status).toBe(400)
  })

  it.each([
    ['a phone with too few digits', { ...BODY, contact: { ...BODY.contact, phone: '12345' } }],
    ['a missing consent', { ...BODY, consent: false }],
    ['a key that is not a UUID', { ...BODY, key: 'not-a-uuid' }],
    ['no lines', { ...BODY, items: [] }],
    ['a short address', { ...BODY, contact: { ...BODY.contact, address: 'Мск' } }],
  ])('answers 400 for %s and makes no marketplace call', async (_, body) => {
    const fetchMock = marketplace(created)
    expect((await action(post(body))).status).toBe(400)
    expect(fetchMock).not.toHaveBeenCalled()
  })

  it('answers 502 and sets no cookie when the redirect is not https', async () => {
    marketplace(() => created('http://gateway.test/pay'))
    const response = await action(post(BODY))
    expect(response.status).toBe(502)
    expect(response.headers.get('set-cookie')).toBeNull()
  })

  it('answers the result page with the cookie when the contract is already completed', async () => {
    marketplace(
      () =>
        new Response(
          JSON.stringify({
            data: {
              token: TOKEN,
              redirect_url: REDIRECT,
              total: '100.00',
              currency: 'RUB',
              status: 'completed',
            },
          }),
          { status: 201, headers: { 'content-type': 'application/json' } },
        ),
    )
    const response = await action(post(BODY))
    const text = await response.text()

    expect(response.status).toBe(200)
    expect(JSON.parse(text)).toEqual({ redirectUrl: '/installment/result' })
    expect(text).not.toContain(TOKEN)
    expect(response.headers.get('set-cookie')).toBe(
      `installment=${TOKEN}; HttpOnly; Secure; SameSite=Lax; Path=/installment; Max-Age=1209600`,
    )
  })

  it('answers 502 and sets no cookie for a completed contract with a bad token', async () => {
    marketplace(
      () =>
        new Response(
          JSON.stringify({
            data: {
              token: 'short',
              redirect_url: REDIRECT,
              total: '100.00',
              currency: 'RUB',
              status: 'completed',
            },
          }),
          { status: 201, headers: { 'content-type': 'application/json' } },
        ),
    )
    const response = await action(post(BODY))
    expect(response.status).toBe(502)
    expect(response.headers.get('set-cookie')).toBeNull()
  })

  it('answers 422 and sets no cookie when the marketplace refuses', async () => {
    marketplace(
      () =>
        new Response(JSON.stringify({ error: { code: 'insufficient_stock', message: 'no' } }), {
          status: 422,
          headers: { 'content-type': 'application/json' },
        }),
    )
    const response = await action(post(BODY))
    expect(response.status).toBe(422)
    expect(response.headers.get('set-cookie')).toBeNull()
    expect(await response.text()).not.toContain('insufficient_stock')
  })

  it('answers 503 when the marketplace cannot be reached', async () => {
    vi.stubGlobal(
      'fetch',
      vi.fn(async () => {
        throw new TypeError('fetch failed')
      }),
    )
    expect((await action(post(BODY))).status).toBe(503)
  })

  it('logs no name, phone or address', async () => {
    const errorLog = vi.spyOn(console, 'error')
    marketplace(
      () =>
        new Response(JSON.stringify({ error: { code: 'bad', message: 'x' } }), {
          status: 422,
          headers: { 'content-type': 'application/json' },
        }),
    )
    await action(post(BODY))
    const logged = JSON.stringify(errorLog.mock.calls)
    expect(logged).not.toContain('Анна')
    expect(logged).not.toContain('999')
    expect(logged).not.toContain('Тверская')
  })

  it('sends the test buyer code to the marketplace when the cookie is set', async () => {
    const fetchMock = marketplace(created)
    await action(post(BODY, { cookie: `installment_preview=${PREVIEW}` }))
    const [, init] = fetchMock.mock.calls[0] as unknown as [string, RequestInit]
    expect(new Headers(init.headers).get('X-Connect-Installments-Preview')).toBe(PREVIEW)
  })

  it('sends the keys it replaces to the marketplace', async () => {
    const fetchMock = marketplace(created)
    const replaces = [OLD_KEY, OTHER_KEY]
    await action(post({ ...BODY, replaces }))
    const [, init] = fetchMock.mock.calls[0] as unknown as [string, RequestInit]
    expect(JSON.parse(String(init.body)).replaces).toEqual(replaces)
  })

  it.each([
    ['a value that is not a UUID', ['not-a-uuid']],
    ['more than ten keys', Array.from({ length: 11 }, (_, index) => uuidOf(index))],
    ['a value that is not a list', OLD_KEY],
    ['null instead of a list', null],
  ])('answers 400 for %s and makes no marketplace call', async (_, replaces) => {
    const fetchMock = marketplace(created)
    expect((await action(post({ ...BODY, replaces }))).status).toBe(400)
    expect(fetchMock).not.toHaveBeenCalled()
  })

  it('accepts exactly ten replaced keys', async () => {
    const fetchMock = marketplace(created)
    const replaces = Array.from({ length: 10 }, (_, index) => uuidOf(index))
    expect((await action(post({ ...BODY, replaces }))).status).toBe(200)
    const [, init] = fetchMock.mock.calls[0] as unknown as [string, RequestInit]
    expect(JSON.parse(String(init.body)).replaces).toEqual(replaces)
  })

  it('sends the chosen programme to the marketplace', async () => {
    const fetchMock = marketplace(created)
    await action(post({ ...BODY, program: 'murabaha' }))
    const [, init] = fetchMock.mock.calls[0] as unknown as [string, RequestInit]
    expect(JSON.parse(String(init.body)).program).toBe('murabaha')
  })

  it('answers 400 for an unknown programme and makes no marketplace call', async () => {
    const fetchMock = marketplace(created)
    expect((await action(post({ ...BODY, program: 'loan' }))).status).toBe(400)
    expect(fetchMock).not.toHaveBeenCalled()
  })

  it('answers 405 to GET', async () => {
    const { loader } = await import('~/routes/installment-start')
    expect(loader().status).toBe(405)
  })
})
