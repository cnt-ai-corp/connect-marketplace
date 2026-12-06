# Connect Market npm packages

The TypeScript packages are published to npm under the `@cnt-ai` scope:
`@cnt-ai/market-core`, `@cnt-ai/market-sdk`, `@cnt-ai/market-admin-sdk` and `@cnt-ai/market-seller-sdk`.

## Publish

Publishing runs in the **Connect Market packages** workflow
(`.github/workflows/connect-publish.yml`). Nothing is published from a laptop.

1. Open the workflow in GitHub Actions and run it with `workflow_dispatch`.
   The default is a dry run: it builds the packages and uploads the tarballs as
   an artifact. Nothing reaches npm.
2. To publish, run it again with `dry_run` unchecked, or push a tag named
   `packages-v<something>`. Publishing uses the `NPM_TOKEN` secret.
3. `connect_patch` (0 to 99, default 0) sets the last number of the version.
   Upstream `6.0.7` becomes `6.0.700` with 0 and `6.0.712` with 12. Use a new
   number when we ship a fix on the same upstream version. Versions that already
   exist on npm are skipped.

To try the build locally without publishing:

```sh
node --test scripts/connect-publish.test.mjs
node scripts/connect-publish.mjs --pack-only --out /path/to/folder
```

## Use

Install under the name your code already imports:

```sh
pnpm add @spree/sdk@npm:@cnt-ai/market-sdk
```

Import paths stay `@spree/sdk`, `@spree/core`, `@spree/admin-sdk` and
`@spree/seller-sdk`. The source in this repository keeps the `@spree/*` names,
and the script rewrites only the published `package.json` files.
