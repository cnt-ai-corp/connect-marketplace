# T28 — Translation tool and CI check

Read `README.md` in this folder first. Design: `docs/plans/connect-market-russian.md`.

## Goal

One Ruby script that exports untranslated text in small files, imports the translations, and fails when Russian is incomplete or broken.

## You own these files

Create: `deploy/connect-market/i18n/ru.rb`, `deploy/connect-market/i18n/test_ru.rb`. Edit: `.github/workflows/connect-ci.yml`.

## Context

- Use only the Ruby standard library (`json`, `yaml`, `fileutils`, `minitest` in the test). It must run on Ruby 3.4 (this Mac) and 4.0. No Rails.
- **Panel sources (JSON).** English → Russian file:
  - `packages/dashboard-core/src/locales/en.json` → `ru.json` beside it
  - `packages/dashboard/src/locales/en.json` → `ru.json`
  - `packages/seller-dashboard/src/locales/en.json` → `ru.json`
  - `deploy/connect-market/dashboard-brand/locales/en.json` → `ru.json`
- **Rails sources (YAML).** All `spree/{core,api,emails}/config/locales/en.yml` and `spree/providers/*/config/locales/en.yml`. Russian that exists: the `ru.yml` beside each, then `deploy/connect-market/server/config/locales/connect_market.ru.yml` (written by hand, never change it). Output: `deploy/connect-market/server/config/locales/spree.ru.yml`, the only YAML file the tool writes. `connect_market.ru.yml` wins over `spree.ru.yml`, which wins over the gems: the tool must not write a key that `connect_market.ru.yml` already has.
- YAML 1.1 reads the keys `on`, `off`, `yes`, `no` as booleans, and Psych does too. Keep keys as the strings written in the file (parse with `YAML.parse` and walk the node tree). When writing, quote such keys. Values keep their Ruby type; only String values are translated. Arrays of strings are one entry per element; nil and non-string values are skipped.
- **Plurals.** Russian needs `one`, `few`, `many`, `other`.
  - JSON: a group is a set of sibling keys `<base>_one` and `<base>_other` (both present), or a lone `<base>_other` whose text has `{{count}}` and where `pl.json` beside the English file has `<base>_few`. The Russian file must have `<base>_one`, `_few`, `_many`, `_other`. `_zero` is translated only when English has it. A key like `reason_other` without a group is a normal key.
  - YAML: a hash whose keys are a subset of zero/one/two/few/many/other and include both `one` and `other`.

## Work

Commands (paths are relative to the repository root, found from `__dir__`):

1. `ruby ru.rb export <dir> [--size 11000]`
   - Finds every string that is missing in Russian. A plural group is missing when any of its four forms is missing; then all four are exported. An existing Russian value that has a problem listed under `check` is exported as missing too.
   - Writes `<dir>/NNN.src.json` (`001`, `002`, …): `{ "<source id>|<dotted key>": { "en": "…" } }`. For plural forms `en` is the English text of `other` (or of `one` for the `one` form), plus `"form": "few"`.
   - Source ids: `core`, `dashboard`, `seller`, `brand`, `rails`. Keys may contain dots or digits themselves, so keep the path in a way that import can resolve without guessing.
   - The same key with the same English text in two JSON sources is exported once; import writes it to every source that has it.
   - Files follow the source order, keep whole plural groups together, and hold about `--size` characters of English each. Do not mix `rails` with the panels in one file.
   - Text that contains `Spree` as a product name is exported as is; the translator replaces it.
   - Prints the number of files, and entries and characters per source.
2. `ruby ru.rb import <dir>`
   - Reads every `<dir>/NNN.ru.json`: `{ "<same id>": "перевод" }`. Reports unknown ids, ids missing compared with the `.src.json`, and the problems listed under `check`. If there is any problem, it exits 1 **without writing anything**. Otherwise it merges into the Russian files.
   - JSON output: key order of the English file (plural forms in the order one, few, many, other), two-space indent, trailing newline, non-ASCII written as is. Keys that are no longer in English are dropped.
   - YAML output: root `ru:`, `line_width: -1`, first line is the comment `# Written by deploy/connect-market/i18n/ru.rb. Do not edit by hand.` It holds only what the gems lack or have wrong.
   - `ruby ru.rb lint <NNN.src.json> <NNN.ru.json>` runs the same checks for one file, for the translators.
3. `ruby ru.rb check` — exits 1 and lists every problem:
   - an English key without Russian (Rails: in the merged Russian of all files), or a plural group without all four forms;
   - an empty value;
   - placeholders that differ from English: `{{…}}`, `%{…}`, `$t(…)`, HTML-like tags (`<strong>`, `</strong>`, `<0>`, `<br/>`), compared as sorted lists. For the form `one` compare with the English `one`, but allow Russian to have the count placeholder when English `one` has none (Russian `one` is also 21);
   - the word `Spree`, `open source`, `открытый исходный код` or `spreecommerce` outside API names (`X-Spree-*`, `Spree::`, `@spree/`);
   - a value that equals English, has Latin letters, no Cyrillic, and is longer than 3 characters, unless the text is only placeholders, code, a URL, an upper-case abbreviation, an e-mail address or one of these product names: Connect Market, Connect ID, Stripe, Adyen, PayPal, Avalara, EasyPost, Meilisearch, Klaviyo, API, SDK, MCP, SKU, or its id is in the frozen list `SAME_AS_ENGLISH` in the script (start with an empty list; the orchestrator fills it after the translation).
   - Problems in the gems' own `ru.yml` count too, because people see them; `spree.ru.yml` overrides them.
4. CI: in `connect-ci.yml` add a job `i18n` on `ubuntu-latest` without a container: checkout, `ruby deploy/connect-market/i18n/test_ru.rb`, `ruby deploy/connect-market/i18n/ru.rb check`. Add `packages/*/src/locales/**`, `deploy/connect-market/dashboard-brand/**` and `deploy/connect-market/i18n/**` to both `paths` lists.

## Tests

In a temporary folder with tiny fixtures (the script takes the root from the environment variable `I18N_ROOT` when it is set):

1. Export finds a missing key, skips a present one, expands a plural group to four forms.
2. `reason_other` without a `_one` sibling and without `{{count}}` stays a normal key.
3. Export, import, then check is clean; a second export has no entries.
4. Import refuses a lost `{{count}}` and writes nothing.
5. YAML keys `on` and `no` survive as strings, and the hand-written `connect_market.ru.yml` wins.
6. Check reports each problem listed above.

## Acceptance

- `ruby deploy/connect-market/i18n/test_ru.rb` passes.
- `export` on the real files works; report the counts per source. Expect about 190,000 characters for the panels and 45,000 for Rails, more with the plural forms.
- `check` fails now, with a readable list. That is expected until the translations are in.

## Forbidden

Everything else. Do not create the Russian files yourself.
