import { getCatalog, marketEnv } from '~/lib/catalog.server'
import { getSite } from '~/lib/site.server'

// Fills the catalog and settings caches when the server starts, so the first visitor does not wait for the API.
// Skipped outside production and when the marketplace variables are not all set, so builds and tests make no requests.
export function warmUp(): void {
  if (process.env.NODE_ENV !== 'production') return
  try {
    marketEnv()
  } catch {
    return
  }
  getCatalog().catch((error: unknown) => {
    console.error('Catalog could not be loaded at start; it will be retried on a visit', error)
  })
  getSite().catch((error: unknown) => {
    console.error('Site settings could not be loaded at start', error)
  })
}
