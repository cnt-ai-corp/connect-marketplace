# T19 — Developer documentation index

Read `README.md` in this folder first. T12, T18, T20 and T21 must be finished.

## Goal

One Russian entry page that sends every reader to the right guide, and links between all guides that work.

## You own these files

Create:
- `deploy/connect-market/docs/README.ru.md`

Edit:
- `deploy/connect-market/README.md`: add one line near the top, «Документация для разработчиков и подключения AI-агентов: `docs/README.ru.md`».
- Relative links inside `deploy/connect-market/docs/**/*.md`: only fix links that are broken. Change no other text.

## Forbidden

- Rewriting the guides. If a guide is wrong, list the problem in NOTES.
- Brand words in prose.

## `docs/README.ru.md` contents

1. One paragraph: what Connect Market offers developers.
2. **«Кто вы?»** table:

   | Вы | Что читать |
   | --- | --- |
   | Делаете свой сайт или приложение для покупателей | `developers/storefront-sdk.ru.md` |
   | Продавец: связать свой сайт или склад с магазином | `seller-integrations.ru.md` |
   | Сотрудник: автоматизировать бэк-офис | `developers/admin-sdk.ru.md` |
   | Хотите подключить AI-агента | `mcp/README.ru.md` |

3. **Пакеты.** Table: package → install command → what it is for. `@cnt-ai/market-sdk`, `@cnt-ai/market-admin-sdk`, `@cnt-ai/market-seller-sdk`, `@cnt-ai/market-core`. Check the names with `npm view`. Explain the alias in one sentence.
4. **Адреса API.** Store `/api/v3/store`, Seller `/api/v3/seller`, Admin `/api/v3/admin`, and the three MCP URLs.
5. **Ключи и доступ — кратко.** A table: `pk_` (public, store), `sk_` (secret, full back office), `csk_` (seller key, one seller, scoped), OAuth (people: staff and buyers).
6. **Примеры.** Links to `examples/storefront-sdk`, `examples/admin-sdk` and `examples/seller-sync`.
7. **Поддержка.** The same contact placeholder T20 used.

## Checks

Write a throwaway node script in `/private/tmp/claude-501/s/163303915253/scratchpad/` that finds every relative Markdown link in `deploy/connect-market/docs/**/*.md` and `deploy/connect-market/README.md`, and checks that the target file exists. Run it and paste its summary. It must report 0 broken links.

## Checklist

- [ ] Index covers every audience, package, API base, key type and example.
- [ ] 0 broken relative links.
- [ ] Only the listed files changed.
