import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import { loader } from '~/routes/cart'

const PREVIEW = 'p'.repeat(24)

function get(cookie?: string) {
  const request = new Request('https://movlaev.test/cart', { headers: cookie ? { cookie } : {} })
  return { request, params: {}, context: {} } as unknown as Parameters<typeof loader>[0]
}

describe('cart headers', () => {
  it('passes the loader Cache-Control on to the page, and sets nothing otherwise', async () => {
    const { headers } = await import('~/routes/cart')
    expect(
      headers({ loaderHeaders: new Headers({ 'Cache-Control': 'private, no-store' }) }),
    ).toEqual({ 'Cache-Control': 'private, no-store' })
    expect(headers({ loaderHeaders: new Headers() })).toEqual({})
  })
})

describe('cart loader', () => {
  beforeEach(() => {
    vi.stubEnv('MARKET_API_URL', 'https://market.test')
    vi.stubEnv('MARKET_PUBLISHABLE_KEY', 'pk_test')
    vi.stubEnv('MARKET_SELLER_ID', 'sel_test')
    vi.spyOn(console, 'error').mockImplementation(() => {})
    vi.stubGlobal(
      'fetch',
      vi.fn(async () => new Response(null, { status: 404 })),
    )
  })

  afterEach(() => {
    vi.unstubAllEnvs()
    vi.unstubAllGlobals()
    vi.restoreAllMocks()
  })

  it('reports no installment when the marketplace does not offer it', async () => {
    const result = await loader(get())
    expect(result).toEqual({ installment: false })
  })

  it('sends a test buyer page with a private, no-store cache header', async () => {
    const result = (await loader(get(`installment_preview=${PREVIEW}`))) as unknown as {
      data: { installment: boolean }
      init: { headers: Record<string, string> }
    }
    expect(result.data).toEqual({ installment: false })
    expect(result.init.headers).toEqual({ 'Cache-Control': 'private, no-store' })
  })
})
