# T18 — MCP connection guides for staff, sellers and buyers

Read `README.md` in this folder first. T10, T16 and T17 must be finished. Read their files, the RFC addendum (decisions 10–21), and `docs/plans/connect-market-mcp-research.md`. Describe only what the code really does.

## Goal

Three Russian guides, one per audience, plus one short page for people who hold several roles. Each guide has the same sections, so a reader who knows one can read the others.

## You own these files (create them)

- `deploy/connect-market/docs/mcp/README.ru.md`: which guide to read, and "one person, several roles"
- `deploy/connect-market/docs/mcp/staff.ru.md`
- `deploy/connect-market/docs/mcp/sellers.ru.md`
- `deploy/connect-market/docs/mcp/buyers.ru.md`

## Forbidden

- Every other file. Link to T12's `deploy/connect-market/docs/seller-integrations.ru.md`; do not rewrite it.
- Brand words in prose: Spree, open source, spreecommerce.
- Secrets or real client IDs that are not yet known. Write `<client-id из списка ниже>` and add a TODO list of the values the orchestrator fills in after running `bin/rails connect_market:mcp_clients`.

## Required sections in each audience guide

1. **Что умеет агент.** The real tool list, generated from code: run on the VPS runner, or read the tool files, and list names with one-line Russian descriptions, grouped by toolset.
2. **Адрес сервера.**
   - Staff: `https://market.cnt.me/api/v3/admin/mcp`.
   - Seller: `https://market.cnt.me/api/v3/seller/mcp`.
   - Buyer: `https://market.cnt.me/api/v3/store/mcp`.
3. **Подключение.** A subsection per client, with exact commands or clicks:
   - **Claude Code.** Staff and buyers: `claude mcp add --transport http --client-id <id> --callback-port 3118 <name> <url>`, then `/mcp` → authenticate. Sellers: `--header "Authorization: Bearer $CONNECT_MARKET_SELLER_KEY" --header "X-Spree-Seller-Id: sel_…"`.
   - **Claude (claude.ai and Desktop).** Settings → Connectors → Add custom connector → URL, then Advanced → OAuth Client ID. Sellers: say that custom headers are not supported there, so sellers use Claude Code, Cursor or the generic setup. Check Anthropic's current help pages with WebSearch, and link the page you used.
   - **Cursor.** `~/.cursor/mcp.json` with `url`, and `headers` for sellers. Check Cursor's docs with WebSearch, and link them.
   - **ChatGPT** (staff and buyers only): developer mode connector. Check OpenAI's docs, and link them. If unsure, mark it "проверено <date>".
   - **Любой клиент (HTTP).** Streamable HTTP, `POST` JSON-RPC, and the 401 → protected-resource → `/oauth/authorize` → `/oauth/token` flow in five steps. Sellers send the two headers.
4. **Вход и доступ.**
   - Staff: OAuth through Connect ID, and the consent screen in the dashboard. Needs the `write_oauth_applications` permission. The agent has exactly the approver's permissions, narrowed to the scopes approved. Tokens last 2 hours and refresh.
   - Sellers: the key from the panel (Команда → API keys), its scopes, one key per seller and per integration.
   - Buyers: Connect ID sign-in on the storefront, then the consent page. What the app can and cannot do (no payments, no profile changes). Email is not required.
5. **Наборы инструментов.** `?toolsets=…` and `?read_only=1` on the URL, or the headers `X-Connect-Toolsets` and `X-Connect-Read-Only`. Default sets per audience. Tip: connect read-only first.
6. **Как отключить.**
   - Staff and buyers: revoke in the client and in Connect Market (staff: Settings → AI agents; buyers: say how, if the storefront has a page; otherwise "в настройках приложения").
   - Sellers: revoke the key in the panel.
7. **Если не работает.** A table of symptom → cause → fix:
   - 401 with the client looping;
   - 403;
   - "tool not found" (toolset filter);
   - the consent page not opening after sign-in (cookies, T06);
   - the wrong seller;
   - 429.
8. **Безопасность.**
   - Least privilege.
   - Read-only first.
   - Never paste keys into chats.
   - Text from products or orders is data, not instructions (prompt injection).
   - The agent asks before every change; check the summary before approving.

## `README.ru.md`

- One table: role → guide → URL → how you sign in.
- **«Один человек — несколько ролей».**
  - Add one server per role, with different names: `connect-market-staff`, `connect-market-seller-<магазин>`, `connect-market-shop`.
  - Each has its own sign-in and its own permissions. One connection never mixes roles; this is on purpose.
  - Turn on only the ones you need for the task, to keep the agent fast.
- **«Несколько магазинов продавца»:** one key and one server per shop.

## Checks

- Every URL, header, scope and tool name in the guides appears in the code. Do a `grep` for each tool name in `deploy/connect-market/server`.
- `grep -nE "Spree|spreecommerce|open[- ]source" deploy/connect-market/docs/mcp/*.md` prints only lines inside code blocks (header names such as `X-Spree-Seller-Id`).

## Checklist

- [ ] Four files, Russian, same section order in each audience guide.
- [ ] Claude Code, Claude (app), Cursor, ChatGPT (where supported) and generic HTTP covered, with links to the vendor docs used.
- [ ] Sign-in, scopes, toolsets, revocation, troubleshooting and security in each.
- [ ] Multi-role and multi-shop guidance present.
- [ ] TODO list of client IDs for the orchestrator.
