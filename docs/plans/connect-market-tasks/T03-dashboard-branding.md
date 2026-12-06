# T03 — Admin dashboard and seller panel branding

Read `README.md` in this folder first.

## Goal

The admin dashboard (`/dashboard`) and the seller panel (`/sellers`) show the Connect Market brand: tab titles, favicons and login artwork, with no Spree text and no links to spreecommerce.org, discord.spreecommerce.org or github.com/spree. Change as few upstream files as possible: new files go in `deploy/connect-market/dashboard-brand/`, and the starters get small wiring edits.

## You own these files

Create:
- `deploy/connect-market/dashboard-brand/vite-plugin.mjs`
- `deploy/connect-market/dashboard-brand/docs.ts` (replacement for `packages/dashboard-core/src/lib/docs.ts`)
- `deploy/connect-market/dashboard-brand/feedback-link.ts` (replacement for `packages/dashboard/src/lib/feedback-link.ts`)
- `deploy/connect-market/dashboard-brand/login-artwork.png` and `login-artwork-dark.png`: 1200×1600 PNGs rendered from `deploy/connect-market/brand/logo.svg` (see step 4)
- `deploy/connect-market/dashboard-brand/locales/<code>.json` for each of: `ar de en es fr ja pl vi zh-CN`
- `packages/seller-dashboard-starter/public/` with `favicon.svg`, `favicon.ico`, `favicon-16x16.png`, `favicon-32x32.png`, `apple-touch-icon.png` (copies from `deploy/connect-market/brand/`: `favicon.svg`, `favicon.ico`, `favicon-16.png`, `favicon-32.png`, `favicon-180.png`)

Edit (only what is described):
- `packages/dashboard-starter/index.html`: `<title>Spree Admin</title>` becomes `<title>Connect Market</title>`.
- `packages/seller-dashboard-starter/index.html`:
  - `<title>Spree Seller Panel</title>` becomes `<title>Connect Market — кабинет продавца</title>`;
  - add the same three `<link rel="icon" …>` / `apple-touch-icon` lines the admin starter has, right before `<title>`.
- `packages/dashboard-starter/public/*`: replace the binary files with ours under the same names:
  - `favicon.svg` ← `favicon.svg`
  - `favicon.ico` ← `favicon.ico`
  - `favicon-16x16.png` ← `favicon-16.png`
  - `favicon-32x32.png` ← `favicon-32.png`
  - `apple-touch-icon.png` ← `favicon-180.png`
  - `android-chrome-192x192.png` ← `favicon-192.png`
  - `android-chrome-512x512.png` ← `favicon-512.png`
- `packages/dashboard-starter/vite.config.ts` and `packages/seller-dashboard-starter/vite.config.ts`:
  - add `import { connectMarketBrand } from '../../deploy/connect-market/dashboard-brand/vite-plugin.mjs'`;
  - put `connectMarketBrand()` **first** in the `plugins` array.
- `packages/dashboard-starter/src/plugins.ts` and `packages/seller-dashboard-starter/src/plugins.ts`: append the locale registration from step 3 (imports of our JSON files plus the `addResourceBundle` loop). It must live in the starter, because a file under `deploy/` cannot resolve `@spree/*` packages: pnpm installs them only inside each package's own `node_modules`. Files under `deploy/` may only be JSON, PNG, or TS that uses `import type` (esbuild erases type imports).
- `deploy/connect-market/Dockerfile`, dashboards stage:
  - after `COPY packages ./packages`, add `COPY deploy/connect-market/dashboard-brand ./deploy/connect-market/dashboard-brand`;
  - set `VITE_SPREE_ENTERPRISE_PREVIEWS=false` on **both** build commands, for example `VITE_SPREE_ENTERPRISE_PREVIEWS=false VITE_BASE_PATH=/dashboard/ pnpm --dir …`.
- `deploy/connect-market/Dockerfile.dockerignore`: if it excludes `deploy/connect-market/dashboard-brand`, stop excluding it.

## Forbidden

- Any file in `packages/dashboard`, `packages/dashboard-core`, `packages/dashboard-ui` or `packages/seller-dashboard`. Use the Vite plugin swap instead.
- Changing behaviour other than text, links and images.

## Step 1 — Vite plugin

`vite-plugin.mjs` exports `connectMarketBrand()`, returning a Vite plugin object with `name: 'connect-market-brand'` and `enforce: 'pre'`:

```js
import { fileURLToPath } from 'node:url'
import path from 'node:path'

const here = path.dirname(fileURLToPath(import.meta.url))
// upstream file (path suffix, posix) → our replacement
const SWAPS = [
  ['packages/dashboard-core/src/lib/docs.ts', path.join(here, 'docs.ts')],
  ['packages/dashboard/src/lib/feedback-link.ts', path.join(here, 'feedback-link.ts')],
  ['packages/dashboard/src/assets/login_sidebar_background.png', path.join(here, 'login-artwork.png')],
  ['packages/dashboard/src/assets/login_sidebar_background_dark.png', path.join(here, 'login-artwork-dark.png')],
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
```

Keep it exactly like this unless the build proves it wrong. Workspace packages may resolve through `node_modules/@spree/...` symlinks. If the swap does not apply, print `resolved.id` in a test build to see the real path, and add a match for that form too (for example `/@spree/dashboard-core/src/lib/docs.ts`).

## Step 2 — replacement modules

- `docs.ts`: copy `packages/dashboard-core/src/lib/docs.ts` exactly (same exports, same function signatures, same comments allowed), then change only:
  - `DOCS_BASE_URL = 'https://cnt.me'`
  - `COMMUNITY_URL = 'https://cnt.me'`
  - `CONTACT_URL = 'https://cnt.me'`
  - make `docsUrl(path)` return `'https://cnt.me'` for every path, but keep returning `path` unchanged when it already starts with `http`.
- `feedback-link.ts`: copy `packages/dashboard/src/lib/feedback-link.ts` exactly, then change only:
  - `REPOSITORY_URL = 'https://cnt.me'`
  - `ISSUE_FORM_URL = 'https://cnt.me'`
  - `DISCUSSION_URL = 'https://cnt.me'`
  - in `discussionBody`, the text `Spree ${spreeVersion}` becomes `Connect Market ${spreeVersion}`.

  Keep every export and type identical, because other files import them. The only import allowed is the existing `import type { DeveloperInspectorEntry } from '@spree/dashboard-core'` — it must stay `import type` (a value import from `deploy/` cannot resolve).

## Step 3 — locale overrides

1. Find every translation value that mentions Spree, open source, GitHub or Discord:
   ```bash
   cd /Users/zurabmagomadov/projects/connect-marketplace
   node -e '
   const fs=require("fs");const files=process.argv.slice(1);
   const walk=(o,p,f)=>Object.entries(o).forEach(([k,v])=>typeof v==="object"?walk(v,p?p+"."+k:k,f):(/spree|open[- ]source|github|discord/i.test(v)&&console.log(f+"\t"+(p?p+"."+k:k)+"\t"+v)));
   for(const f of files) walk(JSON.parse(fs.readFileSync(f)),"",f)' packages/dashboard/src/locales/en.json packages/dashboard-core/src/locales/en.json packages/seller-dashboard/src/locales/en.json
   ```
2. For each locale code `ar de en es fr ja pl vi zh-CN`, create `deploy/connect-market/dashboard-brand/locales/<code>.json`. It contains only the matching keys, as a nested object with the same paths, taken from that locale's own file (`packages/dashboard/src/locales/<code>.json` merged with `packages/dashboard-core/src/locales/<code>.json`), rewritten:
   - "Spree Commerce", "Spree" → "Connect Market"
   - "Spree Enterprise" → "Connect Market"
   - remove sentences that invite users to GitHub, Discord, open source or "upgrade Spree"; keep the rest of the sentence meaningful
   - `admin.app_name` = "Connect Market" in every locale
   - do not touch `{{placeholders}}`; every placeholder in the original must stay
3. Append to each starter's `src/plugins.ts` (admin starter already has `import { i18n } from '@spree/dashboard'`; reuse it there; the seller starter must import `i18n` from `@spree/dashboard-core` — check `grep -n "i18n" packages/dashboard-core/src/index.ts`):
   ```ts
   import cmAr from '../../../deploy/connect-market/dashboard-brand/locales/ar.json'
   // …one import per locale: de en es fr ja pl vi zh-CN (zh-CN → cmZhCN)…
   const connectMarketLocales = { ar: cmAr, de: cmDe, en: cmEn, es: cmEs, fr: cmFr, ja: cmJa, pl: cmPl, vi: cmVi, 'zh-CN': cmZhCN }
   for (const [code, bundle] of Object.entries(connectMarketLocales)) {
     i18n.addResourceBundle(code, 'translation', bundle, true, true)
   }
   ```
   In the admin starter, the existing `en` starter bundle line must stay; put ours **after** it. Verify the relative path from `packages/<starter>/src/` to `deploy/` (three `..`). If the starter's tsconfig refuses JSON outside `src` (error mentions `rootDir` or `include`), report it instead of changing tsconfig.

## Step 4 — login artwork

Render two 1200×1600 PNGs with Playwright from `packages/dashboard`, where `@playwright/test` is installed:
- light: background `#f4f4f5`, logo colour `#111111`;
- dark: background `#0e0e0e`, logo colour `#ffffff`.

The logo is `deploy/connect-market/brand/logo.svg`, 700 px wide, centred. Write a throwaway script in `/private/tmp/claude-501/s/163303915253/scratchpad/` and run it with `node` from `packages/dashboard` (copy it into the folder, run it, delete it). Look at the result with your image viewer, if you have one.

## Step 5 — build and verify

```bash
cd /Users/zurabmagomadov/projects/connect-marketplace
pnpm exec biome check --write deploy/connect-market/dashboard-brand/*.ts deploy/connect-market/dashboard-brand/*.mjs packages/dashboard-starter/src/plugins.ts packages/seller-dashboard-starter/src/plugins.ts packages/dashboard-starter/vite.config.ts packages/seller-dashboard-starter/vite.config.ts
pnpm exec turbo build --filter "@spree/dashboard-starter^..." --filter "@spree/seller-dashboard-starter^..." --filter "!@spree/cli"
VITE_SPREE_ENTERPRISE_PREVIEWS=false VITE_BASE_PATH=/dashboard/ pnpm --dir packages/dashboard-starter build
VITE_SPREE_ENTERPRISE_PREVIEWS=false VITE_BASE_PATH=/sellers/ pnpm --dir packages/seller-dashboard-starter build
for d in packages/dashboard-starter/dist packages/seller-dashboard-starter/dist; do
  echo "== $d"; grep -rhoE "spreecommerce\.org[^\"' ]*|discord\.spreecommerce|github\.com/spree[^\"' ]*|Spree Admin|Spree Seller Panel|open-source Spree" "$d" | sort | uniq -c
done
```

The final grep must print nothing except the `==` header lines. If anything remains, find where it comes from (`grep -rn` in `packages/*/src`) and report it in NOTES. Do not edit upstream packages.

Also run `pnpm --filter @spree/dashboard-starter exec tsc --noEmit -p .` and the same for `@spree/seller-dashboard-starter`.

## Checklist

- [ ] No file changed in `packages/dashboard`, `dashboard-core`, `dashboard-ui` or `seller-dashboard`.
- [ ] Both builds succeed; type checks pass.
- [ ] The dist grep shows no Spree or spreecommerce links or titles.
- [ ] The swapped docs, feedback and artwork files are used (confirm with the grep: no `spreecommerce.org/docs` in dist).
- [ ] Locale overrides exist for all 9 locales, and the placeholders are preserved.
- [ ] Favicons replaced (admin) and added (seller).
- [ ] Dockerfile copies `dashboard-brand` and disables the enterprise previews.
- [ ] `git status` lists only the files above.
