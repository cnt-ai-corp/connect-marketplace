import { afterEach, describe, expect, it, vi } from 'vitest'

async function freshModules() {
  vi.resetModules()
  const site = await import('~/lib/site.server')
  const config = await import('~/lib/config.server')
  return { ...site, ...config }
}

function stubSiteResponse(response: Response) {
  vi.stubGlobal(
    'fetch',
    vi.fn(async () => response),
  )
}

function setMarketEnv() {
  vi.stubEnv('MARKET_API_URL', 'https://market.test')
  vi.stubEnv('MARKET_PUBLISHABLE_KEY', 'pk_test')
  vi.stubEnv('MARKET_SELLER_ID', 'sel_test')
}

describe('getSite and contacts', () => {
  afterEach(() => {
    vi.unstubAllEnvs()
    vi.unstubAllGlobals()
    vi.useRealTimers()
  })

  it('throws without the marketplace variables and makes no request', async () => {
    vi.stubEnv('MARKET_API_URL', '')
    vi.stubEnv('MARKET_PUBLISHABLE_KEY', '')
    vi.stubEnv('MARKET_SELLER_ID', '')
    const fetchMock = vi.fn()
    vi.stubGlobal('fetch', fetchMock)
    const { getSite } = await freshModules()
    await expect(getSite()).rejects.toThrow('Set MARKET_API_URL')
    expect(fetchMock).not.toHaveBeenCalled()
  })

  it('takes the WhatsApp number from the settings before OWNER_WHATSAPP', async () => {
    setMarketEnv()
    vi.stubEnv('OWNER_WHATSAPP', '78880000000')
    stubSiteResponse(Response.json({ data: { settings: { whatsapp: '+7 (999) 000-00-00' } } }))
    const { getSite, getSiteConfig } = await freshModules()
    const config = getSiteConfig(await getSite())
    expect(config.ownerWhatsapp).toBe('79990000000')
    expect(config.ownerTelegram).toBe('+79990000000')
  })

  it('falls back to OWNER_WHATSAPP when the site answers 404', async () => {
    setMarketEnv()
    vi.stubEnv('OWNER_WHATSAPP', '78880000000')
    vi.spyOn(console, 'error').mockImplementation(() => {})
    stubSiteResponse(
      Response.json({ error: { code: 'not_found', message: 'Not found' } }, { status: 404 }),
    )
    const { getSite, getSiteConfig } = await freshModules()
    const settings = await getSite()
    expect(settings).toEqual({})
    expect(getSiteConfig(settings).ownerWhatsapp).toBe('78880000000')
  })

  it('waits 10 seconds before asking again after a failed load', async () => {
    setMarketEnv()
    vi.useFakeTimers({ toFake: ['Date'] })
    const errorLog = vi.spyOn(console, 'error').mockImplementation(() => {})
    const fetchMock = vi.fn(async () =>
      Response.json({ error: { code: 'not_found', message: 'Not found' } }, { status: 404 }),
    )
    vi.stubGlobal('fetch', fetchMock)
    const { getSite } = await freshModules()
    expect(await getSite()).toEqual({})
    expect(await getSite()).toEqual({})
    expect(fetchMock).toHaveBeenCalledTimes(1)
    expect(errorLog).toHaveBeenCalledTimes(1)

    vi.setSystemTime(Date.now() + 10_000)
    expect(await getSite()).toEqual({})
    expect(fetchMock).toHaveBeenCalledTimes(2)
  })
})
