import path from 'node:path'
import { fileURLToPath } from 'node:url'

const here = path.dirname(fileURLToPath(import.meta.url))
// upstream file (path suffix, posix) → our replacement
const SWAPS = [
  ['packages/dashboard-core/src/lib/docs.ts', path.join(here, 'docs.ts')],
  ['packages/dashboard/src/lib/feedback-link.ts', path.join(here, 'feedback-link.ts')],
  [
    'packages/dashboard/src/assets/login_sidebar_background.png',
    path.join(here, 'login-artwork.png'),
  ],
  [
    'packages/dashboard/src/assets/login_sidebar_background_dark.png',
    path.join(here, 'login-artwork-dark.png'),
  ],
]

export function connectMarketBrand() {
  return {
    name: 'connect-market-brand',
    enforce: 'pre',
    async resolveId(source, importer, options) {
      if (!importer) return null
      const resolved = await this.resolve(source, importer, { ...options, skipSelf: true })
      if (!resolved) return null
      const id = resolved.id.split('?')[0].split(path.sep).join('/')
      const swap = SWAPS.find(([suffix]) => id.endsWith(suffix))
      return swap ? swap[1] : null
    },
  }
}
