# T31 — Storefront: the last English text

Read `README.md` in this folder first (golden rules apply). Repository: `/Users/zurabmagomadov/projects/connect-market-storefront`. Read its `AGENTS.md`.

## Goal

A Russian buyer sees no English text, also when something fails.

## Context

`messages/*.json` are complete (six languages: de, en, es, fr, pl, ru). `DEFAULT_LOCALE` is in `src/i18n/locales.ts`. Text outside the message files:

- `src/app/global-error.tsx`: `lang="en"` and three English texts. It replaces the whole page, so there is no translation provider. Use a small map by language, choosing the language from the second part of the path (`/ru/ru/...`), then the default. Russian: «Что-то пошло не так», «Произошла непредвиденная ошибка. Попробуйте ещё раз.», «Попробовать снова».
- `src/lib/data/*.ts`: fallback messages passed as the last argument or returned as `error` (`payment.ts`, `customer.ts`, `checkout.ts`, `addresses.ts`, `credit-cards.ts`, `data-requests.ts` and any others).
- `src/components/checkout/{ExpressCheckoutButton,StripePaymentForm,AdyenPaymentForm}.tsx`: fallback messages.
- `aria-label="Category navigation"` in `src/app/[country]/[locale]/(storefront)/layout.tsx:153`, `aria-label="Breadcrumb"` in `SellerHeader.tsx:41` and `CollectionHeader.tsx:39`.
- `src/lib/utils/filters.ts:90` "Out of Stock" and the labels around it, `src/lib/constants/policies.ts` names, `src/lib/markdown/pages.ts:50,195`.
- `src/lib/store.ts:49,56`: without settings the site starts as `us`/`en`. Make it `ru`/`ru`. The same defaults in `src/lib/spree/middleware.ts`, `src/i18n/locales.ts` and `.env.example`, if a person would see English because of them.
- `src/lib/utils/payment-gateway.ts:102` and `src/lib/utils/price-buckets.ts:18`: number formats with `"en"`. Change them only if a person sees the result.
- `src/lib/emails/*.tsx` and the subjects in `src/lib/webhooks/handlers.ts`: English only. These emails are sent only when `SPREE_WEBHOOK_SECRET` is set, which production does not do today, but they must not be English the day it is.

## Work

1. Server code: `getTranslations` from `next-intl/server`, in the request's language. Client code: `useTranslations`. Follow how the repository already does it. If a value returned by a server action is already replaced by a translated text before it is shown, leave it and note it.
2. New texts go to all six `messages/*.json` files under fitting names, translated into each language.
3. Emails: the handlers know the order's or customer's locale (check the event payload for `locale`); use it, otherwise the default locale. Pass a translator or a ready dictionary to the templates. Set `<Html lang>`. Money and dates use that locale. Subjects too.
4. Error text that only developers see (`throw new Error`, webhook JSON replies, console) stays English.
5. Terms: `/Users/zurabmagomadov/projects/connect-marketplace/deploy/connect-market/i18n/GLOSSARY.md`. Brand rule: no Spree.

## Tests

Extend the existing Vitest tests: `global-error` in Russian and in German, one data fallback in Russian, one email rendered in Russian with a Russian subject, the defaults of `store.ts`.

## Acceptance

`pnpm run check`, `pnpm exec tsc --noEmit`, the unit tests and `npx tsx scripts/check-locale-parity.ts` all pass. Report every English text you left and why.

## Forbidden

The other repository, commits, production.
