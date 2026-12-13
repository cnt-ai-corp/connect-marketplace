# T26 — Storefront: internal API address stays out of the page

Repository: the storefront fork (`connect-market-storefront`), not this one.

## Goal

On the new platform `SPREE_API_URL` may be an internal address such as `http://web:3000`. The browser must never see it.

## Context

- `src/components/layout/DocumentShell.tsx:8-17` puts the origin of `SPREE_API_URL` into `<link rel="preconnect">` and `<link rel="dns-prefetch">`.
- `src/lib/spree/config.ts` uses the same variable for server-side calls. That stays as it is.

## You own these files

- Edit `src/components/layout/DocumentShell.tsx`.
- Create `src/components/layout/__tests__/public-origin.test.ts` and, if a separate module makes it testable, `src/components/layout/public-origin.ts`.

## Steps

1. Compute the origin from `SPREE_IMAGES_URL` when it is set, otherwise from `SPREE_API_URL`. The same order is used in `next.config.ts`.
2. Return it only when the protocol is `https:`. Otherwise, or when the URL is malformed, return nothing, and the two `<link>` tags are not rendered.
3. Search `src/` for any other place where `SPREE_API_URL` or the client's `baseUrl` reaches HTML, a redirect, a cookie, a JSON response or a client component. Do not fix it: list it in the report with `file:line`.

## Tests

1. An `https` API address gives its origin.
2. `http://web:3000` gives nothing.
3. `SPREE_IMAGES_URL` wins over `SPREE_API_URL`.
4. A malformed or empty value gives nothing.

## Acceptance

The new tests, the type check and the linter pass with the commands from `package.json`. `git status` shows only the files above.

## Forbidden

Other files, lock files, commits and pushes.

## Report

The files, the real output of the checks, the list from step 3, and every decision this brief did not cover.
