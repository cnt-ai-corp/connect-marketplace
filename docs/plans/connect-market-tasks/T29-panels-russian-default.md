# T29 — Both panels start in Russian

Read `README.md` in this folder first. Design: `docs/plans/connect-market-russian.md`.

## Goal

A person who opens the staff dashboard or the seller panel for the first time sees Russian, including the sign-in page. A language the person picked earlier still wins.

## Context

- `packages/dashboard-core/src/lib/i18n.ts` falls back to `'en'` in: `readStoredLocale` (line 68), `reconcileStoreDefaultLocale` (line 115: `if (current !== 'en') reloadSoon()`), `sessionLocale` (line 194). `fallbackLng: 'en'` must stay.
- `packages/seller-dashboard/src/components/account-dialog.tsx:52` and `packages/dashboard/src/components/spree/profile-dialog.tsx:47` end with `: 'en'` when the active language is unknown.
- `packages/` is upstream code: never edit it. `deploy/connect-market/dashboard-brand/vite-plugin.mjs` already rewrites upstream source during the build; both panels use it.
- Translators create `packages/{dashboard-core,dashboard,seller-dashboard}/src/locales/ru.json` and `deploy/connect-market/dashboard-brand/locales/ru.json` later. While they do not exist, use a temporary `{}` file only for your own build and remove it.
- Numbers and dates without a locale (`toLocaleString()`, `toLocaleDateString()`) follow the browser language, so an English browser shows `12/14/2026` inside Russian text. Places: `packages/dashboard/src/tables/price-lists.tsx:72,81`, `components/spree/sellers/seller-onboarding-card.tsx:301`, `routes/_authenticated/$storeId/index.tsx:502`, `packages/dashboard-core/src/components/export-button.tsx:190`, `import-wizard-dialog.tsx:514-548`, `packages/dashboard-ui/src/ui/chart.tsx:86`.

## You own these files

Edit: `deploy/connect-market/dashboard-brand/vite-plugin.mjs`, `packages/dashboard-starter/src/plugins.ts`, `packages/seller-dashboard-starter/src/plugins.ts`, `packages/dashboard-starter/index.html`, `packages/seller-dashboard-starter/index.html`.
Create: `deploy/connect-market/dashboard-brand/vite-plugin.test.mjs`.

## Work

1. In the plugin add a list of exact source replacements per file suffix (the three places in `i18n.ts` and the two dialogs), `'en'` → `'ru'`. Match a piece of code long enough to be unique. When a listed file is transformed and a piece is not found, call `this.error(...)` with the file and the piece, so the build stops.
2. Also stop a production build in `buildEnd` when `dashboard-core/src/lib/i18n.ts` was never transformed. The plugin runs `enforce: 'pre'`, so it sees the original TypeScript. Check that the file reaches the plugin in both panels, also with the published package path (`/@spree/dashboard-core/src/`).
3. Bare `toLocaleString()` and `toLocaleDateString()` in UI sources (the `UI_SOURCE_DIRS` folders plus `/packages/dashboard-ui/src/` and `/@spree/dashboard-ui/src/`): rewrite empty calls to `toLocaleString(document.documentElement.lang || undefined)`, and the same for dates. Only calls with no arguments.
4. Import the brand `ru.json` in both `plugins.ts` and add `ru` to `connectMarketLocales`, the same way as `pl`.
5. `<html lang="ru">` in both `index.html`.
6. If other code that people see still falls back to English, report it.

## Tests

`node --test deploy/connect-market/dashboard-brand/vite-plugin.test.mjs`: run the plugin's `transform` on the real upstream files and check each replacement; check that a changed upstream file raises an error; check that calls with arguments are untouched.

## Acceptance

- The test passes.
- Both starters build as in `deploy/connect-market/Dockerfile` (`VITE_BASE_PATH=/dashboard/ pnpm --dir packages/dashboard-starter build`, and `/sellers/` for the other). Run `pnpm install --frozen-lockfile` first if `node_modules` is missing. Leave no build output that git would see.
- `pnpm exec biome check` is clean for your files.
- `git status` shows only your files (and other agents' files).

## Forbidden

Any other file in `packages/`, commits, production.
