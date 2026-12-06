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

const UI_SOURCE_DIRS = [
  '/packages/dashboard/src/',
  '/packages/dashboard-core/src/',
  '/packages/seller-dashboard/src/',
  '/@spree/dashboard/src/',
  '/@spree/dashboard-core/src/',
  '/@spree/seller-dashboard/src/',
  '/packages/sdk-core/src/',
  '/@spree/sdk-core/src/',
  // The dashboards import the built SDKs, which bundle sdk-core's links.
  '/packages/admin-sdk/dist/',
  '/@spree/admin-sdk/dist/',
  '/packages/seller-sdk/dist/',
  '/@spree/seller-sdk/dist/',
]
const UI_SOURCE_EXTENSIONS = /\.(?:ts|tsx|js|mjs|cjs|json)$/
const LINK_REWRITES = [
  [/https:\/\/demo\.spreecommerce\.org[^'"`\s)]*/g, 'https://market.cnt.me'],
  [/https:\/\/(?:www\.)?spreecommerce\.org[^'"`\s)]*/g, 'https://cnt.me'],
  [/https:\/\/github\.com\/spree\/[^'"`\s)]*/g, 'https://cnt.me'],
  [/https:\/\/discord\.spreecommerce\.org[^'"`\s)]*/g, 'https://cnt.me'],
]
const TITLE_REWRITES = [
  ["'Spree Admin'", "'Connect Market'"],
  ['"Spree Admin"', '"Connect Market"'],
  ["'Spree Seller Panel'", "'Connect Market'"],
  ['"Spree Seller Panel"', '"Connect Market"'],
  ['open-source Spree', 'Connect Market'],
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
    transform(code, id) {
      const clean = id.split('?')[0].split(path.sep).join('/')
      if (!UI_SOURCE_DIRS.some((dir) => clean.includes(dir))) return null
      if (!UI_SOURCE_EXTENSIONS.test(clean)) return null
      // Order matters: the demo host must be rewritten before the bare spreecommerce.org host.
      let next = code
      for (const [pattern, replacement] of LINK_REWRITES) {
        next = next.replace(pattern, replacement)
      }
      for (const [literal, replacement] of TITLE_REWRITES) {
        next = next.replaceAll(literal, replacement)
      }
      // The staff MCP is registered under connect-market-staff, so the connect sheet suggests that name.
      if (clean.endsWith('/components/spree/mcp-connect-sheet.tsx')) {
        next = next
          .replaceAll(` spree \${url}`, ` connect-market-staff \${url}`)
          .replaceAll('mcp add spree ', 'mcp add connect-market-staff ')
      }
      return next === code ? null : { code: next, map: null }
    },
  }
}
