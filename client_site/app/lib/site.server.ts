import { defineStoreExtension } from '@spree/sdk'
import { marketMode, storeClient } from '~/lib/catalog.server'
import type { SiteSettings } from '~/lib/types'

const CACHE_MS = 60_000
let cache: { value: SiteSettings; expiresAt: number } | null = null

interface SiteResponse {
  data: { settings: SiteSettings | null }
}

const siteStore = defineStoreExtension('site', ({ request }) => ({
  get: () => request<SiteResponse>('GET', '/connect/site'),
}))

// Texts and contacts the owner sets in the marketplace. Empty in the demo and when the site cannot be read.
export async function getSite(): Promise<SiteSettings> {
  const market = marketMode()
  if (!market) return {}
  const now = Date.now()
  if (cache && cache.expiresAt > now) return cache.value
  try {
    const response = await storeClient(market).extend(siteStore).site.get()
    const value = response.data.settings ?? {}
    cache = { value, expiresAt: now + CACHE_MS }
    return value
  } catch (error) {
    console.error('Site settings could not be loaded from the marketplace', error)
    return cache?.value ?? {}
  }
}
