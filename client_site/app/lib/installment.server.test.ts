import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'

const TOKEN = 'Ab3_'.repeat(11)
const PREVIEW = 'p'.repeat(24)

async function fresh() {
  vi.resetModules()
  return import('~/lib/installment.server')
}

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { 'content-type': 'application/json' },
  })
}

describe('installmentAvailable', () => {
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

  it('reads the marketplace answer', async () => {
    const mod = await fresh()
    vi.stubGlobal(
      'fetch',
      vi.fn(async () => json({ data: { available: true } })),
    )
    expect(await mod.installmentAvailable()).toBe(true)
  })

  it('is false when the marketplace answers 404', async () => {
    const mod = await fresh()
    vi.stubGlobal(
      'fetch',
      vi.fn(async () => json({ error: {} }, 404)),
    )
    expect(await mod.installmentAvailable()).toBe(false)
  })

  it('is false when the marketplace cannot be reached', async () => {
    const mod = await fresh()
    vi.stubGlobal(
      'fetch',
      vi.fn(async () => {
        throw new TypeError('fetch failed')
      }),
    )
    expect(await mod.installmentAvailable()).toBe(false)
  })

  it('is false when the marketplace is not configured', async () => {
    vi.stubEnv('MARKET_API_URL', '')
    const mod = await fresh()
    expect(await mod.installmentAvailable()).toBe(false)
  })

  it('sends a test buyer code with every request, and never shares that answer with visitors', async () => {
    const mod = await fresh()
    const fetchMock = vi.fn(async (_url: unknown, init?: RequestInit) => {
      const preview = new Headers(init?.headers).get('X-Connect-Installments-Preview')
      return json({ data: { available: preview === PREVIEW } })
    })
    vi.stubGlobal('fetch', fetchMock)

    expect(await mod.installmentAvailable(PREVIEW)).toBe(true)
    expect(await mod.installmentAvailable(null)).toBe(false)
    expect(await mod.installmentAvailable(PREVIEW)).toBe(true)

    // Every test buyer call reaches the marketplace; the visitor answer is cached after one call.
    expect(fetchMock).toHaveBeenCalledTimes(3)
    expect(await mod.installmentAvailable(null)).toBe(false)
    expect(fetchMock).toHaveBeenCalledTimes(3)
  })
})

describe('cookies and links', () => {
  it('reads the purchase token only when it has the right shape', async () => {
    const mod = await fresh()
    const withCookie = (cookie: string) =>
      new Request('https://movlaev.test/', { headers: { cookie } })
    expect(mod.readInstallmentToken(withCookie(`x=1; installment=${TOKEN}`))).toBe(TOKEN)
    expect(mod.readInstallmentToken(withCookie('installment=availability'))).toBeNull()
    expect(mod.readInstallmentToken(withCookie(`installment_preview=${TOKEN}`))).toBeNull()
  })

  it('reads the test buyer code from its own cookie', async () => {
    const mod = await fresh()
    const request = new Request('https://movlaev.test/', {
      headers: { cookie: `installment_preview=${PREVIEW}` },
    })
    expect(mod.readPreviewCode(request)).toBe(PREVIEW)
    expect(mod.readPreviewCode(new Request('https://movlaev.test/'))).toBeNull()
  })

  it('accepts only https redirect addresses', async () => {
    const mod = await fresh()
    expect(mod.isSecureUrl('https://gateway.example/pay')).toBe(true)
    expect(mod.isSecureUrl('http://gateway.example/pay')).toBe(false)
    expect(mod.isSecureUrl('javascript:alert(1)')).toBe(false)
    expect(mod.isSecureUrl('not a url')).toBe(false)
  })

  it('sets the purchase cookie with every required attribute', async () => {
    const mod = await fresh()
    expect(mod.installmentCookie(TOKEN)).toBe(
      `installment=${TOKEN}; HttpOnly; Secure; SameSite=Lax; Path=/installment; Max-Age=1209600`,
    )
  })

  it('keeps the purchase cookie for 14 days, so a down payment can wait up to 10', async () => {
    const mod = await fresh()
    expect(mod.installmentCookie(TOKEN)).toContain('Max-Age=1209600')
  })
})

describe('installmentPrograms', () => {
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

  const ITEMS = [{ variant_id: 'var_1', quantity: 1 }]

  it.each([
    ['a 503', () => new Response('down', { status: 503 })],
    ['a 429', () => new Response('slow down', { status: 429 })],
    ['an answer without a list', () => json({ data: { programs: [] } })],
  ])('is null for %s', async (_, answer) => {
    const mod = await fresh()
    vi.stubGlobal(
      'fetch',
      vi.fn(async () => answer()),
    )
    expect(await mod.installmentPrograms(ITEMS)).toBeNull()
  })

  it('is null when the connection breaks', async () => {
    const mod = await fresh()
    vi.stubGlobal(
      'fetch',
      vi.fn(async () => {
        throw new TypeError('fetch failed')
      }),
    )
    expect(await mod.installmentPrograms(ITEMS)).toBeNull()
  })

  it('is null when the marketplace is slower than 4 seconds', async () => {
    vi.useFakeTimers()
    const mod = await fresh()
    vi.stubGlobal(
      'fetch',
      vi.fn(() => new Promise<Response>(() => {})),
    )
    const pending = mod.installmentPrograms(ITEMS)
    await vi.advanceTimersByTimeAsync(4_000)
    expect(await pending).toBeNull()
  })

  it('is an empty list for a 422 answer', async () => {
    const mod = await fresh()
    vi.stubGlobal(
      'fetch',
      vi.fn(async () => json({ error: {} }, 422)),
    )
    expect(await mod.installmentPrograms(ITEMS)).toEqual([])
  })

  it('is an empty list when the marketplace has none', async () => {
    const mod = await fresh()
    vi.stubGlobal(
      'fetch',
      vi.fn(async () => json({ data: [] })),
    )
    expect(await mod.installmentPrograms(ITEMS)).toEqual([])
  })
})
