import { defineStoreExtension } from '@spree/sdk'
import { CACHE_FRESH_MS, CACHE_RETRY_MS, marketEnv, storeClient } from '~/lib/catalog.server'
import { createSwrCache } from '~/lib/swr-cache.server'
import type { SiteSettings } from '~/lib/types'

interface SiteResponse {
  data: { settings: SiteSettings | null }
}

const siteStore = defineStoreExtension('site', ({ request }) => ({
  get: () => request<SiteResponse>('GET', '/connect/site'),
}))

const siteCache = createSwrCache<SiteSettings>({
  load: async () => {
    const response = await storeClient(marketEnv()).extend(siteStore).site.get()
    return response.data.settings ?? {}
  },
  freshMs: CACHE_FRESH_MS,
  retryMs: CACHE_RETRY_MS,
})

// Without a value to show, a failed load is not repeated before this time.
let retryAt = 0

// Texts and contacts the owner sets in the marketplace. Empty when they cannot be read yet.
export async function getSite(): Promise<SiteSettings> {
  marketEnv()
  if (Date.now() < retryAt) return {}
  try {
    return await siteCache.get()
  } catch (error) {
    if (Date.now() >= retryAt) {
      console.error('Site settings could not be loaded from the marketplace', error)
    }
    retryAt = Date.now() + CACHE_RETRY_MS
    return {}
  }
}
