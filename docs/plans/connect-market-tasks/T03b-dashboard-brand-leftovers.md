# T03b — Remove the remaining upstream links and titles from the dashboard builds

Read `README.md` in this folder first. T03 is done; read `deploy/connect-market/dashboard-brand/vite-plugin.mjs` first.

## Goal

After the admin and seller panel builds, the dist still contains hard-coded upstream strings that come from files we may not edit:
- `packages/dashboard/src/components/spree/storefront-connect-sheet.tsx`: `github.com/spree/storefront`, `demo.spreecommerce.org`, a docs URL;
- `packages/dashboard/src/routes/_authenticated/$storeId/settings/store.tsx`: docs URLs;
- `packages/dashboard-core/src/components/**/route-announcer.tsx` (find it): the default title `Spree Admin`;
- `packages/dashboard/src/lib/enterprise-previews.ts`: `SPREE_ENTERPRISE_URL`.

Fix them at build time with a `transform` hook in our existing Vite plugin. No upstream file changes.

## You own

- `deploy/connect-market/dashboard-brand/vite-plugin.mjs` (edit)

## Forbidden

- Any file under `packages/` and any other file.
- Rewriting anything in `node_modules` paths other than our workspace packages (`/packages/dashboard`, `/packages/dashboard-core`, `/packages/seller-dashboard`, `/packages/dashboard-ui`, including their `node_modules/@spree/...` symlink forms).
- Touching locale JSON: our runtime overrides already replace those strings. Bundled originals in dist are acceptable.

## Steps

1. Add to the plugin object a `transform(code, id)` hook:
   - return null unless `id` (query stripped, posix separators) contains one of `/packages/dashboard/src/`, `/packages/dashboard-core/src/`, `/packages/seller-dashboard/src/`, `/@spree/dashboard/src/`, `/@spree/dashboard-core/src/`, `/@spree/seller-dashboard/src/`, and ends with `.ts`, `.tsx`, `.js` or `.mjs`;
   - apply these replacements in order, with plain `replaceAll` on string content (regexes only where shown):
     - `/https:\/\/(?:www\.)?spreecommerce\.org[^'"`\s)]*/g` → `https://cnt.me`
     - `/https:\/\/demo\.spreecommerce\.org[^'"`\s)]*/g` → `https://market.cnt.me` (apply this one FIRST, before the previous line)
     - `/https:\/\/github\.com\/spree\/[^'"`\s)]*/g` → `https://cnt.me`
     - `/https:\/\/discord\.spreecommerce\.org[^'"`\s)]*/g` → `https://cnt.me`
     - the exact literals `'Spree Admin'` → `'Connect Market'`, `"Spree Admin"` → `"Connect Market"`, `'Spree Seller Panel'` → `'Connect Market'`, `"Spree Seller Panel"` → `"Connect Market"`;
   - return `{ code: next, map: null }` only when something changed, else null.
2. Rebuild exactly as in T03 step 5 (both starters, with `VITE_SPREE_ENTERPRISE_PREVIEWS=false`), and run T03's dist grep, but exclude locale chunks. Print hits per file:
   ```bash
   for d in packages/dashboard-starter/dist packages/seller-dashboard-starter/dist; do echo "== $d"; grep -rlE "spreecommerce\.org|github\.com/spree|Spree Admin|Spree Seller Panel" "$d" | while read f; do echo "$f: $(grep -oE 'spreecommerce\.org[^"'"'"' ]*|github\.com/spree[^"'"'"' ]*|Spree Admin|Spree Seller Panel' "$f" | sort -u | tr '\n' ' ')"; done; done
   ```
   Every remaining hit must be inside a locale bundle (a chunk built from `locales/*.json`; check by opening it, it is a big JSON-like object of translations). Report any other remaining hit with its source.
3. `pnpm exec biome check --write deploy/connect-market/dashboard-brand/vite-plugin.mjs`, then both `tsc --noEmit` checks from T03.
4. Do not run Ruby specs; this task has no Ruby.

## Checklist

- [ ] Only `vite-plugin.mjs` changed.
- [ ] Both builds pass; type checks pass.
- [ ] No upstream link or title outside locale bundles in either dist.
