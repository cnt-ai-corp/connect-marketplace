import path from 'node:path'
import { fileURLToPath } from 'node:url'
import { SOURCE_SWAPS } from './source-swaps.mjs'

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
// The shared UI design system only gets the date and number locale fix below.
const LOCALE_ONLY_DIRS = ['/packages/dashboard-ui/src/', '/@spree/dashboard-ui/src/']
const UI_SOURCE_EXTENSIONS = /\.(?:ts|tsx|js|mjs|cjs|json)$/
// A panel's own files are only in its own build; files of the shared packages are in both.
const PANEL_DIRS = ['/dashboard/src/', '/seller-dashboard/src/']
const START_LOCALE_CORE_SUFFIX = '/dashboard-core/src/lib/i18n.ts'
// Without a locale argument, dates and numbers follow the browser, not the page language.
const BARE_LOCALE_CALL = /\.toLocale(String|DateString)\(\)/g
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

function swapSource(code, file, clean, ctx) {
  let next = code
  for (const [from, to] of file.pieces) {
    const count = next.split(from).length - 1
    if (count !== 1) {
      ctx.error(
        `connect-market-brand: expected "${from}" once in ${clean}, found ${count}. Update deploy/connect-market/dashboard-brand/source-swaps.mjs for the upstream change.`,
      )
    }
    // A function, so "$" in the new text is taken literally.
    next = next.replace(from, () => to)
  }
  return file.append ? `${next}\n${file.append}\n` : next
}

export function connectMarketBrand() {
  const startLocaleCoreSeen = new Set()
  const swapped = new Set()
  const panelsSeen = new Set()
  let isBuild = false
  return {
    name: 'connect-market-brand',
    enforce: 'pre',
    configResolved(config) {
      isBuild = config.command === 'build'
    },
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
      if (!UI_SOURCE_EXTENSIONS.test(clean)) return null
      const isUiSource = UI_SOURCE_DIRS.some((dir) => clean.includes(dir))
      if (!isUiSource && !LOCALE_ONLY_DIRS.some((dir) => clean.includes(dir))) return null
      if (clean.endsWith(START_LOCALE_CORE_SUFFIX)) startLocaleCoreSeen.add(clean)

      for (const dir of PANEL_DIRS) if (clean.includes(dir)) panelsSeen.add(dir)

      const file = SOURCE_SWAPS.find(({ suffix }) => clean.endsWith(suffix))
      if (file) swapped.add(file.suffix)
      let next = file ? swapSource(code, file, clean, this) : code
      if (isUiSource) {
        // Order matters: the demo host must be rewritten before the bare spreecommerce.org host.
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
      }
      next = next.replace(
        BARE_LOCALE_CALL,
        (_, kind) => `.toLocale${kind}(document.documentElement.lang || undefined)`,
      )
      return next === code ? null : { code: next, map: null }
    },
    buildEnd(error) {
      if (error) return
      // The plugin runs before the TypeScript compiler, so a missing transform means the language swap never ran.
      if (startLocaleCoreSeen.size === 0) {
        this.error(
          `connect-market-brand: ${START_LOCALE_CORE_SUFFIX} was never transformed, so the panel would start in English.`,
        )
      }
      // A renamed or moved upstream file would otherwise lose its change without a sign.
      if (!isBuild) return
      const missed = SOURCE_SWAPS.filter(({ suffix }) => {
        const panel = PANEL_DIRS.find((dir) => suffix.startsWith(dir))
        return (!panel || panelsSeen.has(panel)) && !swapped.has(suffix)
      })
      if (missed.length > 0) {
        this.error(
          `connect-market-brand: never transformed: ${missed.map(({ suffix }) => suffix).join(', ')}. Update deploy/connect-market/dashboard-brand/source-swaps.mjs for the upstream change.`,
        )
      }
    },
  }
}
