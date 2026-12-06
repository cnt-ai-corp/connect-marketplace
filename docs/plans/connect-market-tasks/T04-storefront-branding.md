# T04 — Storefront branding

Read `README.md` in this folder first.

## Goal

The customer storefront (https://market.cnt.me, repo `/Users/zurabmagomadov/projects/connect-market-storefront`) shows the Connect Market brand. Nothing visible mentions Spree, open source, GitHub, spreecommerce.org, Next.js or Vercel. Keep upstream edits small; the storefront is a fork that is merged from spree/storefront.

All paths below are relative to `/Users/zurabmagomadov/projects/connect-market-storefront`.

## You own these files

Replace (binary, same file name):
- `public/spree.png`: our logo, keeping the file name `spree.png`. **Proportions matter.** The old file is 189×76; ours is much wider (`deploy/connect-market/brand/logo-dark-text.png` is 500×72). First read the `width`/`height` props of the `<Image src="/spree.png">` in `src/components/layout/Header.tsx` and `src/app/[country]/[locale]/(checkout)/layout.tsx`. Then either:
  - (a) render a PNG at the aspect ratio those props expect: our logo centred on a transparent canvas, using Playwright like `deploy/connect-market/brand/` was rendered; or
  - (b) change those two `width`/`height` prop pairs to our 500×72 ratio (e.g. `width={180} height={26}`), and list both files in `CONNECT_MARKET.md`.
  
  Prefer (b) if (a) would make the logo tiny. Check it looks right with a screenshot of `/ru/ru` from a dev or production build, if you can.
- `public/social-image.webp`: convert `deploy/connect-market/brand/social-image.png` to WebP 1200×630. Use `npx --yes sharp-cli -i <png> -o public/social-image.webp`, or Playwright, or any converter that works. The file must be real WebP (`file public/social-image.webp` says "Web/P").
- `src/app/favicon.ico` ← `deploy/connect-market/brand/favicon.ico`

Edit:
- `messages/ru.json` and `messages/en.json`: the keys in the table below.
- `src/components/layout/Footer.tsx`: the demo-only brand block and the bottom "Powered by" line.
- `src/components/home/HeroSection.tsx`: the demo-only GitHub and quickstart buttons.
- `src/lib/store.ts`: `FALLBACK_STORE_NAME` becomes `"Connect Market"`.
- The tests that assert the old fallback, updated to `"Connect Market"`:
  - `src/lib/__tests__/llms-txt.test.ts`
  - `src/app/[country]/[locale]/(storefront)/page.test.tsx`
  - `src/components/**/__tests__/RegionPreferences.test.tsx`
  
  Find them with `grep -rn "Spree Store" src`.
- `CONNECT_MARKET.md`: add a section "Branding" listing every upstream file you edited.

Delete (unused template files):
- `public/next.svg`, `public/vercel.svg`, `public/file.svg`, `public/globe.svg`, `public/window.svg`. Delete only after `grep -rn "next.svg\|vercel.svg\|file.svg\|globe.svg\|window.svg" src` finds no usage.

## Forbidden

- `messages/de.json`, `es.json`, `fr.json`, `pl.json`. Leave them; they are not served for our market.
- Any other file not listed.
- `git commit` and every other git write.

## Text changes (messages)

| Key | ru.json | en.json |
| --- | --- | --- |
| `footer.description` | «Connect Market — маркетплейс товаров от проверенных продавцов.» | "Connect Market — a marketplace of products from verified sellers." |
| `footer.forkOnGithub` | delete the key, and remove its usage in Footer.tsx | same |
| `footer.quickstartGuide` | delete the key, and remove its usage | same |
| `footer.learnMore` | delete the key, and remove its usage | same |
| `footer.poweredBy` | delete the key, and remove its usage | same |
| `footer.copyright` | «© {year} {storeName}. Все права защищены.» (keep the same placeholders the original uses; check them) | "© {year} {storeName}. All rights reserved." |
| `home.heroDescription` | «Товары от проверенных продавцов с доставкой по всей России.» | "Products from verified sellers, delivered across Russia." |
| `home.forkOnGithub`, `home.quickstartGuide` | delete the keys, and remove their usage in HeroSection.tsx | same |

Before deleting a key, check with `grep -rn "<keyName>" src` that only the files you edit use it.

After editing, run `pnpm check:locales`. The script checks that every locale has the same keys as `en.json`. If it fails because de/es/fr/pl still have the deleted keys, **do not delete the keys**. Keep them in `en.json` and `ru.json` with the new neutral text, stop using them in TSX, and note this in NOTES.

## Component changes

- `Footer.tsx`:
  - remove the constants for `github.com/spree/storefront`, the spreecommerce.org quickstart and `https://spreecommerce.org`, and the JSX that renders those links (the block marked "Demo-only");
  - the bottom line becomes `© {year} {storeName}`, followed by the copyright text from `footer.copyright` if it is used, with no "Powered by" and no "Next.js";
  - keep the remaining structure (columns, store links, region preferences) unchanged.
- `HeroSection.tsx`: remove the demo-only GitHub and quickstart buttons and their constants. Keep the heading, the description and the main call-to-action button.

## Verify

```bash
cd /Users/zurabmagomadov/projects/connect-market-storefront
pnpm lint && pnpm exec tsc --noEmit && pnpm check:locales && pnpm test 2>&1 | tail -15
grep -rnE "spreecommerce|github\.com/spree|Spree Commerce|Powered by|открытым исходным|open[- ]source" src messages/ru.json messages/en.json | grep -v "__tests__" || echo "clean"
```

The last command must print `clean`. Lines inside `node_modules` don't count. `@spree/sdk` imports are allowed.

Also run a production build. Get the key the same way as in `CONNECT_MARKET.md`, or skip the build and say so if the key command fails:

```bash
KEY=$(ssh marketplace "cd /opt/marketplace && docker compose exec -T web bin/rails runner 'print Spree::ApiKey.find_by(name: %q(Connect Market storefront)).token' 2>/dev/null" | grep -o 'pk_[A-Za-z0-9]*' | tail -1)
printf 'NEXT_PUBLIC_SITE_URL=https://market.cnt.me\nNEXT_PUBLIC_DEFAULT_COUNTRY=ru\nNEXT_PUBLIC_DEFAULT_LOCALE=ru\n' > .env.production
SPREE_PUBLISHABLE_KEY=$KEY SPREE_API_URL=https://market.cnt.me pnpm build 2>&1 | tail -5
rm -f .env.production
```

This one ssh command is allowed for T04. Never print `$KEY`.

## Checklist

- [ ] Logo, social image and favicon replaced; WebP is real WebP.
- [ ] Footer and hero have no Spree, GitHub or open-source links or text.
- [ ] ru and en copy updated; `check:locales` passes.
- [ ] Fallback store name is "Connect Market"; tests updated and passing.
- [ ] lint, tsc, tests and build pass.
- [ ] The grep prints `clean`.
- [ ] `CONNECT_MARKET.md` lists the edited upstream files.
- [ ] No git writes.
