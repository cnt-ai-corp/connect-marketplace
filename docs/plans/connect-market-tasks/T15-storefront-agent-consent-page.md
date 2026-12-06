# T15 — Storefront: buyer consent page for AI apps

Read `README.md` in this folder first. T13 must be finished: the consent API `GET|POST|DELETE /api/v3/store/connect/oauth/authorization` exists.

Work in `/Users/zurabmagomadov/projects/connect-market-storefront`. All paths below are relative to it.

## Goal

When a buyer connects an AI app (Claude, Cursor) to their Connect Market shopping, the browser opens:

```
/<country>/<locale>/account/agents/authorize?client_id=…&redirect_uri=…&response_type=code&state=…&code_challenge=…&code_challenge_method=S256&resource=…&scope=…
```

The page:
- makes sure the buyer is signed in (Connect ID), and comes back to itself after sign-in;
- shows "<App name> wants to shop for you on Connect Market", what that allows, and where it will send the answer (`redirect_host`);
- has **Allow** and **Deny** buttons;
- after either click, sends the browser to the `redirect_uri` the API returns.

## You own these files

Create:
- `src/app/[country]/[locale]/(storefront)/account/(authenticated)/agents/authorize/page.tsx`
- `src/app/[country]/[locale]/(storefront)/account/(authenticated)/agents/authorize/actions.ts` (server actions)
- `src/app/[country]/[locale]/(storefront)/account/(authenticated)/agents/authorize/ConsentForm.tsx` (client component)
- `src/lib/connect-market/agent-consent.ts` (server-only API helper)
- `src/lib/connect-market/__tests__/agent-consent.test.ts`

Edit:
- `messages/ru.json` and `messages/en.json`: a new `agentConsent` namespace. Also add the same keys, in English, to `de/es/fr/pl.json` only if `pnpm check:locales` requires every locale to have every key (it does; see T04's notes).
- `CONNECT_MARKET.md`: list the new files under a "Buyer AI apps" heading.

## Forbidden

- Any file not listed. In particular, do not edit the `(authenticated)/layout.tsx`. It already redirects signed-out visitors to sign-in and back; rely on that.
- Storing or logging the authorization code or the redirect URI with its code.
- Redirecting anywhere except to the `redirect_uri` the API returned.

## Step 1 — read (do not edit)

- `src/app/[country]/[locale]/(storefront)/account/(authenticated)/layout.tsx`: how a signed-out visitor is redirected with the current path and query (`REQUEST_PATHNAME_HEADER`, `REQUEST_SEARCH_HEADER`, `account-redirect`). Confirm that the query string survives sign-in. If it does not, report it and stop.
- `src/lib/spree/auth-helpers.ts`: `getAuthOptions()` and `withAuthRefresh()`, for calling the API as the signed-in customer.
- `src/lib/spree/index.ts`: how the SDK client is created, and where the API URL and publishable key come from (env `SPREE_API_URL`, `SPREE_PUBLISHABLE_KEY`).
- An existing account page with a server action, for example `profile/`, for the code style, `useTranslations` and the form pattern.

## Step 2 — API helper (`src/lib/connect-market/agent-consent.ts`)

```ts
import "server-only";

export interface ConsentRequest { client_name: string; scopes: string[]; redirect_host: string; resource: string }

const ALLOWED = ["client_id", "redirect_uri", "response_type", "state", "scope", "code_challenge", "code_challenge_method", "resource"] as const;

export function consentQuery(input: URLSearchParams | Record<string, string | string[] | undefined>): string { … } // keep only ALLOWED, first value of each

export async function getConsent(query: string): Promise<ConsentRequest> { … }   // GET
export async function decideConsent(query: string, allow: boolean): Promise<string> { … } // POST or DELETE → redirect_uri
```

- Use `fetch` against `${process.env.SPREE_API_URL}/api/v3/store/connect/oauth/authorization?${query}`, with headers from `getAuthOptions()` (customer bearer) and `X-Spree-Api-Key: process.env.SPREE_PUBLISHABLE_KEY`. Read how `src/lib/spree` builds headers, and reuse it if it exposes a helper.
- Wrap both calls in `withAuthRefresh`.
- On a non-2xx response, throw an `Error` carrying the API's `error.message`.
- `decideConsent` must check that the returned `redirect_uri` is a string starting with `http://localhost`, `http://127.0.0.1`, `https://` or a custom scheme that matches the one in the original query's `redirect_uri`. Otherwise throw. The API already validated it; this is defence in depth.

## Step 3 — page, actions, form

- `page.tsx` (server component):
  - reads `searchParams` and builds `query = consentQuery(searchParams)`;
  - if `client_id` or `redirect_uri` is missing, shows the error state;
  - calls `getConsent(query)`; on error, shows the error message and a link back to the account;
  - renders `<ConsentForm query={query} request={…} />` inside the same container and heading styles as other account pages.
- `actions.ts`: `"use server"`. `export async function decide(query: string, allow: boolean)` calls `decideConsent` and then `redirect(redirectUri)` from `next/navigation`. A `redirect` to an external URL is allowed in server actions.
- `ConsentForm.tsx`: `"use client"`. Two buttons, primary "Allow" and secondary "Deny", disabled while pending (`useTransition`). Text from `useTranslations("agentConsent")`.

Copy (`ru.json`; give `en.json` the English equivalents):
- `title`: «Подключение приложения»
- `heading`: «{client} хочет помогать вам с покупками»
- `allows`: «Приложение сможет: искать товары, собирать корзину, видеть ваши заказы и адреса доставки.»
- `cannot`: «Приложение не сможет оплачивать заказы, менять ваш профиль или удалять аккаунт. Оплату вы всегда подтверждаете сами.»
- `redirect`: «Ответ будет отправлен на {host}.»
- `allow`: «Разрешить»
- `deny`: «Отклонить»
- `revokeHint`: «Отключить приложение можно в любой момент в его настройках.»
- `error`: «Не удалось открыть запрос на подключение.»

## Step 4 — tests and checks

`agent-consent.test.ts` (vitest; follow the existing `src/lib/**/__tests__` style):
1. `consentQuery` keeps only the allowed keys and drops `foo=bar`.
2. `decideConsent` rejects a `redirect_uri` with the scheme `javascript:` (mock `fetch` to return it).
3. `decideConsent` accepts `http://localhost:3118/callback?code=x&state=y`.

Then run:

```bash
pnpm lint && pnpm exec tsc --noEmit && pnpm check:locales && pnpm test 2>&1 | tail -5
```

Then the production build from T04's "Verify" section. Do not print the key.

## Checklist

- [ ] Page lives under the authenticated account layout; signed-out visitors come back after sign-in with the query intact.
- [ ] Allow and Deny call the API and redirect to the returned URI only.
- [ ] Nothing logs or stores the code.
- [ ] Russian and English copy; locales check passes.
- [ ] lint, tsc, tests and build pass.
- [ ] Only the listed files changed; no git writes.
