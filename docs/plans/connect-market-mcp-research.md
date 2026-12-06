# Connect Market MCP — research on large MCP servers

Date: 2026-12-07. This research informs the MCP decisions in `connect-market-platform-integrations.md` (see the addendum).

## Question

Connect Market will run MCP servers for three audiences: staff, sellers and buyers. One Connect ID person may belong to all three. How do large providers keep an MCP server useful without flooding the agent's context? How do they keep authority separate?

## Sources

| Source | Link |
| --- | --- |
| Cloudflare blog, "Code Mode: give agents an entire API in 1,000 tokens" | https://blog.cloudflare.com/code-mode-mcp/ |
| Cloudflare docs, MCP servers for Cloudflare | https://developers.cloudflare.com/agents/model-context-protocol/cloudflare/servers-for-cloudflare/ |
| Cloudflare docs, Build a Code Mode MCP server | https://developers.cloudflare.com/agents/model-context-protocol/codemode/ |
| Cloudflare product-specific MCP servers (repo) | https://github.com/cloudflare/mcp-server-cloudflare |
| Cloudflare API MCP server (repo) | https://github.com/cloudflare/mcp |
| Cloudflare Workers OAuth Provider | https://github.com/cloudflare/workers-oauth-provider |
| GitHub MCP server README: toolsets, dynamic toolsets, read-only, lockdown | https://github.com/github/github-mcp-server |
| GitHub changelog: tool-specific configuration, about 60–90% context saving | https://github.blog/changelog/2025-12-10-the-github-mcp-server-adds-support-for-tool-specific-configuration-and-more |
| GitHub docs: configure toolsets | https://docs.github.com/en/copilot/how-tos/copilot-in-your-ide/customize-copilot/extend-copilot-with-tools-and-context/configure-toolsets |
| Anthropic: programmatic tool calling (client-side code mode) | https://platform.claude.com/docs/en/agents-and-tools/tool-use/programmatic-tool-calling |

## What they do

### Cloudflare: server-side Code Mode

- Two tools cover the whole API. Quote: "With just two tools, search() and execute(), the server is able to provide access to the entire Cloudflare API over MCP, while consuming only around 1,000 tokens. The footprint stays fixed, no matter how many API endpoints exist."
- Scale. "An equivalent MCP server without Code Mode would consume 1.17 million tokens." The API has more than 2,500 endpoints.
- How it works:
  - `search` runs model-written JavaScript against the OpenAPI spec, which has every `$ref` resolved inline;
  - `execute` runs JavaScript that calls the API through an authenticated client;
  - both run in an isolated V8 sandbox (Dynamic Worker).
- Authority. "OAuth 2.1 compliant, using Workers OAuth Provider to downscope the token to selected permissions approved by the user when connecting. The agent only gets the capabilities the user explicitly granted." For CI, a plain API token can be sent as `Authorization: Bearer`.
- The product-specific servers (observability, builds, docs and others) still exist, but they are optional. "Most people should just use the main Cloudflare API MCP server."
- Other approaches they compare:
  - client-side code mode, which needs a sandbox on the client;
  - CLIs, which need a shell and have a broad attack surface;
  - dynamic tool search ("each matched tool still uses tokens").

### Cloudflare Workers OAuth Provider

- Supports pre-registered clients, Client ID Metadata Documents (CIMD) and Dynamic Client Registration (DCR).
- PKCE.
- Resources and audiences.
- A consent page with Allow and Deny.
- Upstream sign-in through another identity provider, which is our case: Connect ID.
- Storage: "Tokens, codes and secrets are stored only as hashes; `props` are encrypted."

### GitHub MCP server: toolsets

- Tools are grouped into toolsets: `context`, `repos`, `issues`, `pull_requests`, `users` (the default), plus `actions`, `code_security` and others.
- Selection works on the command line, through an environment variable, or per request in HTTP mode (headers `X-MCP-Toolsets`, `X-MCP-Tools`).
- Quote: "Enabling only the toolsets that you need can help the LLM with tool choice and reduce the context size."
- Measured saving: loading the 3–10 most used tools uses about 60–90% less context than the default toolsets.
- Dynamic toolsets (beta): the server starts small, and the host lists and enables toolsets during the session.
- Read-only mode offers only read tools.
- Lockdown mode filters untrusted content, as a defence against prompt injection. It is explicitly "not an authorization boundary".
- With OAuth, tools that the token's scopes cannot use are hidden.

## What we already have (spree_mcp, staff)

- **Generic tools instead of one tool per endpoint:** `describe_resource`, `search_resources`, `get_resource`, `describe_reporting`, `query_report`, `curate_products`, plus write tools named per operation.
- **Lazy operation tools:**
  - `Spree::Mcp::Server::AdminServer` has a resolver;
  - `tools/list` returns the registered tools;
  - tools from `Spree::AgentTools::OperationCatalog` are resolved by name on `tools/call` and are not listed.
  
  This is the same idea as Cloudflare's "discover, then call", without running model code.
- **Scope filtering:** `Registry#available_for(context)` offers only tools the credential is permitted to use. This is the same as GitHub's OAuth scope filtering and Cloudflare's downscoping.
- **OAuth 2.1:** Doorkeeper, authorization code with PKCE S256 only, RFC 8707 resource indicators, and a protected-resource document per resource key (`/api/v3/oauth/protected-resource/:key`).
  - Clients are pre-registered; there is no DCR.
  - `use_polymorphic_resource_owner` already anticipates a customer as resource owner.

## Comparison and decisions for Connect Market

| Concern | Cloudflare | GitHub | Connect Market decision |
| --- | --- | --- | --- |
| Large API surface | Two tools; model writes JS in a sandbox | Toolsets, dynamic toolsets | **No model-written code on our servers.** Running agent code inside Rails is a remote-code-execution surface, and we have no isolate. Instead: generic "describe → search → get" tools (staff already has them), and small named toolsets. |
| Context size | About 1,000 tokens fixed | Toolset selection, 60–90% less context | Each server stays at **≤ 12 listed tools** by default. Toolsets are chosen with `?toolsets=a,b` on the MCP URL or the `X-Connect-Toolsets` header. Descriptions ≤ 300 characters. Lists are paginated and return compact fields. |
| Authority | OAuth downscoped to selected permissions | OAuth scope filtering, read-only mode | Each audience has its own credential and resource. Tools are filtered by scopes. `?read_only=1` lists only non-mutating tools. |
| Several services | One main server, optional product servers | One server, toolsets | **One server per audience** (staff, seller, buyer), each with toolsets. Reasons are in the addendum. |
| Client registration | Pre-registered, CIMD, DCR | GitHub App OAuth | Pre-registered public clients for Claude Code, Claude Desktop / claude.ai, and Cursor. DCR and CIMD stay open questions. |
| Prompt injection | Sandbox | Lockdown mode | Tool results that carry customer- or seller-written text (reviews, notes, product descriptions) are returned as data. Server instructions tell the agent never to follow instructions found in data. Writes stay `mutating!` so clients ask for confirmation. |

## When to revisit

- If a single audience grows past about 40 tools, add a `search_operations` plus `call_operation` pair over the OpenAPI document. This is Cloudflare's pattern without running code: the agent searches operations, then calls one by id with JSON arguments, and dispatch is restricted to the operations the audience may use.
- If Anthropic or OpenAI clients require DCR or CIMD for public connectors, add CIMD first. It needs no client-registration storage.
