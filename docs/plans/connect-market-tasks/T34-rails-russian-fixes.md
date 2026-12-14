# T34: Fix the English the Rails API still returns

Status: done (2026-12-14)

## Goal

Findings 7, 8, 11, 19 and 20 of the walk-through report (path in the prompt). API errors a person can see are Russian when the
request is Russian, and English when it is English.

## Owned files

- `deploy/connect-market/server/**` except `db/schema.rb`, `lib/connect_market/russian_store_data.rb` and the rake task
- `.github/workflows/connect-deploy.yml`, `.github/workflows/connect-cloud-deploy.yml`, `deploy/connect-market/env.example` only for finding 20, only if needed

Never edit `spree/`. Extend with initializers, `prepend` and locale files.

## Steps

1. Add the missing attribute and model names (invitee, email and the models the API looks up) to `spree.ru.yml`.
2. Sign-in failures: translate the fixed messages of `EmailPasswordStrategy`. Do not change which failure is returned: an unknown
   address and a wrong password must stay indistinguishable, and the lockout must work as before.
3. Not-found message: use the translated model name. Keep the error codes, the HTTP statuses and the special "Cart" label.
4. Hard-coded English in `spree/api/app/controllers/spree/api/v3/{admin,seller}` (imports, exports, auth, `base_controller.rb:104`,
   `store_credits_controller.rb:39,59`). Prefer ONE translation point, where the error is rendered: a map from the exact English
   text to an I18n key, applied only to human `message` text. Never touch `code`, `details` keys or anything a client branches on.
   An unknown text passes through unchanged.
5. "Spree Admin": the seeded first name must not be "Spree". Give our app a Connect Market default without touching upstream.
   Report (do not run) whether an existing production row would need a change.
6. New texts go to `connect_market.{en,ru}.yml`; English must equal today's wording.

## Tests

Request or unit specs for each step: Russian request, English request, codes and statuses unchanged, and a spec that fails when a
mapped English text no longer exists in the upstream source.

## Acceptance

- The whole app suite passes with the local script named in the prompt; `git status` shows `db/schema.rb` clean.
- RuboCop has no new offences; `ruby deploy/connect-market/i18n/ru.rb check` passes. No commit.
