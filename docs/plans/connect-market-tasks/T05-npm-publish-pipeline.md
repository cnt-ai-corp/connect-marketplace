# T05 — npm publish pipeline under @cnt-ai

Read `README.md` in this folder first.

## Goal

Publish our builds of the TypeScript packages to npmjs under the scope **`@cnt-ai`** (organisation https://www.npmjs.com/settings/cnt-ai). Consumers then stop installing `@spree/*` from npm.

The trick that keeps upstream merges conflict-free: **source stays `@spree/*`; only the published `package.json` changes.**
- Each published package's `name` becomes `@cnt-ai/market-<x>`.
- Each internal dependency becomes an npm alias, so code that imports `@spree/core` still works: `"@spree/core": "npm:@cnt-ai/market-core@6.0.700"`.

## Where you work

You run in an **isolated git worktree** (your current directory is its root, not `/Users/zurabmagomadov/projects/connect-marketplace`). Use paths relative to your worktree root. Run `pnpm install --frozen-lockfile` there first. Builds in your worktree do not disturb other agents.

## You own these files (create them)

- `scripts/connect-publish.mjs`
- `.github/workflows/connect-publish.yml`
- `scripts/connect-publish.test.mjs` (a node test for the pure rewrite function)
- `deploy/connect-market/packages/README.md` (short doc: how to publish, how to consume)

## Forbidden

- Any `package.json` under `packages/`, any source file under `packages/`, `pnpm-lock.yaml`.
- Upstream scripts (`scripts/publish-packages.mjs`, `scripts/version-packages.mjs`) and upstream workflows. Read them for reference only.
- Publishing for real from your machine. You have no npm credentials; real publishing happens only in the GitHub workflow, which the orchestrator runs.
- Removing `LICENSE` files or the `license` field. MIT requires the copyright notice to ship with every copy.

## Packages and order

Phase 1 publishes exactly these four, in this order (dependencies first):

1. `core`
2. `sdk`
3. `admin-sdk`
4. `seller-sdk`

(Source folders: `packages/<folder>`, where the folder name equals the part after `@spree/`.) Keep the list in one array constant `PACKAGES` at the top of the script so phase 2 can append `dashboard-ui`, `dashboard-core`, `dashboard`, `seller-dashboard`, `dashboard-sentry` later; the rewrite logic must already handle peer dependencies for them.

Never publish: `sdk-core` (private, bundled into the SDKs), `cli`, `create-spree-app`, `docs`, the starters, `dashboard-plugin-example`, and (phase 1) the dashboard packages.

## Version scheme

Upstream version `X.Y.Z` → our version `X.Y.(Z*100 + N)`, where `N` comes from env `CONNECT_PATCH` (default `0`), an integer from 0 to 99. Example: `6.0.7` with N=0 gives `6.0.700`; with N=3, `6.0.703`.

Do not use prerelease suffixes: they sort below the upstream version and break existing `^6.0.7` ranges.

## `scripts/connect-publish.mjs`

A Node ESM script with no dependencies beyond Node 22 built-ins. It shells out with `execFileSync` to `pnpm`, `tar` and `npm`.

CLI:
```
node scripts/connect-publish.mjs --pack-only [--out <dir>]   # build + pack + rewrite, write tarballs to <dir> (default .connect-publish/)
node scripts/connect-publish.mjs --publish                     # same, then npm publish each (needs NODE_AUTH_TOKEN)
```

Steps:
1. Run `pnpm exec turbo build` with `--filter "@spree/<name>"` for every package in the list.
2. For each package, in order:
   1. `pnpm pack --pack-destination <tmp>` inside `packages/<folder>`. pnpm pack resolves `workspace:` and `catalog:` ranges.
   2. Extract with `tar -xzf <tgz> -C <stage>/<folder>`; the content lands in `<stage>/<folder>/package/`.
   3. Read `package/package.json` and apply the pure function `rewriteManifest(manifest, { versions, patch })`, exported from the script so the test can import it. It must:
      - set `name` to `@cnt-ai/market-<x>` (from `@spree/<x>`);
      - set `version` to the converted version;
      - in `dependencies` and `optionalDependencies`, replace every `@spree/<y>` that is in our publish list with `"npm:@cnt-ai/market-<y>@<converted exact version of y>"`;
      - in `peerDependencies`, keep the key `@spree/<y>` and set the value to `"npm:@cnt-ai/market-<y>@^<converted version of y>"`. If testing (step 4) shows that npm rejects aliased peers, fall back to deleting those peer entries and moving them to `dependencies` with the same alias, and explain this in NOTES;
      - leave `devDependencies` out entirely (delete the key);
      - delete `scripts.prepack`, `scripts.prepublishOnly`, `scripts.prepare` and `scripts.postinstall` if present;
      - set `repository` to `{ "type": "git", "url": "git+https://github.com/cnt-ai-corp/connect-marketplace.git", "directory": "packages/<folder>" }`;
      - set `homepage` to `https://market.cnt.me` and `bugs` to `{ "url": "https://market.cnt.me" }`;
      - set `description` to `"Connect Market <short purpose>"`, where the purpose comes from a map in the script: core "shared utilities", sdk "storefront SDK", admin-sdk "admin API SDK", seller-sdk "seller API SDK" (add dashboard entries too, for phase 2: dashboard-ui "dashboard UI kit", dashboard-core "dashboard framework", dashboard "admin dashboard", seller-dashboard "seller panel", dashboard-sentry "dashboard Sentry integration");
      - keep `license`, `exports`, `main`, `module`, `types`, `files`, `bin` and `publishConfig` exactly as they are (except `publishConfig.access`, which must be `"public"`).
   4. Write a new `README.md` in `package/` (replace the upstream one) with: the package name `@cnt-ai/market-<x>`, one paragraph, and install instructions that use the alias:
      ```
      pnpm add @spree/<x>@npm:@cnt-ai/market-<x>
      ```
      Import paths stay `@spree/<x>`. The README must not mention Spree as a brand. Package names in code blocks are fine.
   5. Keep `LICENSE` as is.
   6. Repack: `npm pack <stage>/<folder>/package --pack-destination <out>`.
3. With `--publish`, for each tarball, in order:
   - skip it if `npm view @cnt-ai/market-<x>@<version> version` succeeds (already published);
   - otherwise run `npm publish <tgz> --access public --tag latest`.
4. Print a summary table: package, version, published or skipped.

## `scripts/connect-publish.test.mjs`

Use `node:test` and `node:assert`. Import `rewriteManifest` and test:
- a name rewrite;
- the version conversion `6.0.7` with patch 0 → `6.0.700`, and with patch 12 → `6.0.712`;
- dependency aliasing;
- peer aliasing;
- `devDependencies` removed;
- `license` kept;
- a `@spree/` dependency that is NOT in the list is left unchanged.

Run it with `node --test scripts/connect-publish.test.mjs`.

## `.github/workflows/connect-publish.yml`

- Name: `Connect Market packages`.
- Triggers:
  - `workflow_dispatch` with an input `connect_patch` (default `"0"`) and a boolean input `dry_run` (default true);
  - `push` of tags `packages-v*`.
- Permissions: `contents: read`.
- One job on `ubuntu-latest`:
  - `actions/checkout@v4`;
  - `pnpm/action-setup@v4` (version from the root `package.json` `packageManager` field — omit the `version` input so it reads that);
  - `actions/setup-node@v4` with `node-version: 22`, `registry-url: https://registry.npmjs.org`, `cache: pnpm`;
  - `pnpm install --frozen-lockfile`;
  - `node --test scripts/connect-publish.test.mjs`;
  - if `dry_run`: `node scripts/connect-publish.mjs --pack-only`, then upload `.connect-publish/*.tgz` as an artifact;
  - else: `node scripts/connect-publish.mjs --publish` with `env: NODE_AUTH_TOKEN: ${{ secrets.NPM_TOKEN }}`, `CONNECT_PATCH: ${{ inputs.connect_patch || '0' }}`.

The workflow file name must start with `connect-`: a weekly job disables every other workflow in the fork.

## Local verification (required)

1. `node --test scripts/connect-publish.test.mjs`. It must pass.
2. `node scripts/connect-publish.mjs --pack-only --out /private/tmp/claude-501/s/163303915253/scratchpad/cnt-packs`. It must produce 4 tarballs.
3. Consumer test **outside** the workspace:
   ```bash
   T=/private/tmp/claude-501/s/163303915253/scratchpad/consumer && rm -rf $T && mkdir -p $T && cd $T
   npm init -y >/dev/null
   P=/private/tmp/claude-501/s/163303915253/scratchpad/cnt-packs
   # install by file, aliasing to the @spree names consumers use
   npm install "@spree/core@file:$(ls $P/cnt-ai-market-core-*.tgz)" "@spree/sdk@file:$(ls $P/cnt-ai-market-sdk-*.tgz)" "@spree/seller-sdk@file:$(ls $P/cnt-ai-market-seller-sdk-*.tgz)" "@spree/admin-sdk@file:$(ls $P/cnt-ai-market-admin-sdk-*.tgz)" typescript@5
   cat > check.mts <<'EOF'
   import { createClient } from '@spree/sdk'
   import { createSellerClient } from '@spree/seller-sdk'
   import { createAdminClient } from '@spree/admin-sdk'
   console.log(typeof createClient, typeof createSellerClient, typeof createAdminClient)
   EOF
   npx tsc --noEmit --module nodenext --moduleResolution nodenext --skipLibCheck false check.mts && node check.mts
   ```
   First check the real export names in each SDK's `src/index.ts`. Expected output: three `function`s. Report the output exactly.
4. Inspect one rewritten manifest: `tar -xzf $P/cnt-ai-market-sdk-*.tgz -O package/package.json | head -60`. Name, version, aliases and repository must match the rules.

## Checklist

- [ ] Script, test, workflow and doc created; no upstream file changed.
- [ ] Unit test passes.
- [ ] 4 tarballs produced, named `cnt-ai-market-<x>-<version>.tgz`, versions `X.Y.(Z*100+N)`.
- [ ] Rewritten manifests are correct; LICENSE is kept; README is ours.
- [ ] Consumer test type-checks and prints three functions.
- [ ] Workflow defaults to dry run and uses `secrets.NPM_TOKEN` only in the publish step.
- [ ] Nothing was published from the local machine.
