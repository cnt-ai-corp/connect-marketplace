# Connect Market in Russian by default

Status: done, released 2026-12-14

## Goal

Every person sees Russian first: buyers, sellers and staff, on every screen, in every API message and email. Other languages stay available in the language menu.

## What was wrong

- The store already has `admin_locale = ru` and `default_locale = ru`, and the storefront opens in Russian.
- The staff dashboard ships nine languages and the seller panel eight, but no Russian. A person always gets English.
- The panels start in English before sign-in, whatever the store says. The seller panel never reads the store setting.
- The Rails gems have Russian for less than half of the English keys (650 of 1558 in core). The rest falls back to English.
- Names written to the database when the store was created are English: delivery methods, reasons, saved reports, policies.
- The storefront has a few English messages outside its message files.

## Decisions

1. **Russian panel bundles are new files in the upstream folders** `packages/{dashboard-core,dashboard,seller-dashboard}/src/locales/ru.json`. This is a named exception to rule 1 (extend, never edit upstream). The panels find languages with a compile-time file scan of these folders, and a bundle added after start leaves i18next on English and reloads the page in a loop. The change adds files and edits none.
2. **The starting language is changed by our Vite plugin**, not in `i18n.ts`. The build fails when the upstream code it replaces is gone, so an upstream sync cannot bring English back unnoticed.
3. **Missing Rails translations live in our app**, in `deploy/connect-market/server/config/locales/spree.ru.yml`, which loads after the gems.
4. **One tool** (`deploy/connect-market/i18n/ru.rb`) exports what is untranslated, imports translations and checks them. The check runs in CI, so new English text from upstream turns CI red until it is translated.
5. **Database names are translated by a rake task** that changes a name only while it still has the original English value. It prints the old values and can put them back.
6. **MCP tool descriptions stay in English.** AI models read them, people do not.
7. **Translations are written by Sonnet, not Haiku.** People read this text, and the CI check cannot judge quality.
8. **English stays the last fallback** for both the panels and Rails.
9. Units (pounds, inches) and the time zone (UTC) of the store are settings, not language. They are not changed here.
10. **The storefront does not follow the browser's language.** The first release still sent English browsers to the English store. New visitors now get Russian, and a language counts as chosen only with the `cm_locale_choice` cookie.

## Constraints on current work

- A new user-visible string in our code needs a Russian text in the same change.
- After an upstream sync run `ruby deploy/connect-market/i18n/ru.rb check`.

## Tasks

T28 tool and CI, T29 panels start in Russian, T30 Rails, T31 storefront, T32 database names, T33 and T34 fixes after a walk through every panel screen. The translation itself is split into files by the T28 tool. Terms and tone: `deploy/connect-market/i18n/GLOSSARY.md`.
