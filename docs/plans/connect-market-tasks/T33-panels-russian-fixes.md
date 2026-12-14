# T33: Fix what the panel walk-through found

Status: done (2026-12-14)

## Goal

The staff and seller panels show no English to a Russian reader, and `/dashboard/products/new` opens.
Full findings: the report path is given in the prompt. This brief covers findings 1-6, 9, 10, 12-18 and the customers table column.

## Owned files

- `deploy/connect-market/dashboard-brand/**` (plugin, its test, `locales/ru.json`, new helper files)
- `packages/dashboard-starter/{vite.config.ts,src/plugins.ts,src/routeTree.gen.ts}`
- `packages/seller-dashboard-starter/{vite.config.ts,src/plugins.ts}`
- `packages/{dashboard-core,dashboard,seller-dashboard}/src/locales/ru.json`

Do not edit any other file in `packages/` or `spree/`. They are upstream. Change upstream behaviour at build time through
`vite-plugin.mjs`, with the same rule as `START_LOCALE_SWAPS`: each piece must be found exactly once, otherwise the build fails.

## Steps

1. Pass `plugins: []` to `spreeDashboardPlugin` in the staff starter, so the example plugin (Brands) is not shipped. Keep the
   package in `package.json` (the lock file must not change). Rebuild so `routeTree.gen.ts` loses the Brands routes. Check the
   seller starter for the same problem.
2. Dates: `formatStoreDateTime`, `formatStoreDate`, `tax-exemption-certificates-card.tsx`, `order-issued-gift-cards-card.tsx`
   must use the page language. Reuse the date-locale helper `dashboard-ui` already has (see `date-picker.tsx`).
3. Zod messages in the page language, including after a language switch. Must apply to schemas built at import time
   (zod 4 resolves messages when it parses). Custom messages in schemas win, as today.
4. `StatusBadge` without `label`: show a Russian word for the status code in `ru`, keep today's text for other languages and for
   unknown codes. Collect the codes from `statusToneMap` and the call sites in the report. Use neutral forms that fit any noun
   ("Одобрено", "Активно", "Ожидает", "Отменено"). Do not capitalise every word of a label; only the first letter is upper case.
   Same for `tables/stock-locations.tsx`. Role names may stay as they are.
5. "New Order" uses an existing translated key. "Continue with {{provider}}" and `login.sso_failed` get Russian text.
6. The email template editor must open in the store's language when opened directly. Until the store has loaded, the starting
   language must not be fixed to `en`. A draft must never be saved under the wrong language.
7. Add the missing keys (findings 10, 16, 18) and wording fixes (13, 14, 15), `aria-label`s (17), and "Имя" instead of "Название"
   for the customers table column. If that key is shared with things that are not people, do not change the shared key: solve it
   for the customers table only. Same care for every shared key: search its uses first.

## Tests

- One test per new swap in `vite-plugin.test.mjs`: applied once, and a build error when the upstream piece is gone.
- A unit test for the status words (known code, unknown code, other language).

## Acceptance

- Plugin tests pass; `ruby deploy/connect-market/i18n/ru.rb check` and `ruby deploy/connect-market/i18n/test_ru.rb` pass.
- Both starters build with `VITE_BASE_PATH` as in `deploy/connect-market/Dockerfile`; neither build contains "Brands" routes.
- Proven in the built bundles or a local browser with an en-US profile: a date, a zod error, a status, the seller sign-in button.
- Biome is clean on changed files. No commit.
