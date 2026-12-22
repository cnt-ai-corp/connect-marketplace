# Client site movlaev.ru

Status: in progress (2026-12-22)

## Goal

A small, fast, server-rendered shop for one client, built on our Store SDK. It lives in `client_site/` but does not depend on anything else in this repository: the folder can be copied out and built on its own.

## Decisions

- **Framework:** React Router in framework mode with SSR, Tailwind 4, npm with its own lockfile. The parent pnpm workspace does not include it.
- **SDK:** `"@spree/sdk": "npm:@cnt-ai/market-sdk@6.0.700"` from npm, never a path into `packages/`.
- **Data:** the shop is a seller on Connect Market. The site reads that seller's products from the Store API through the SDK (`MARKET_API_URL`, `MARKET_PUBLISHABLE_KEY`, `MARKET_SELLER_ID`), so whatever the client changes in the seller panel or through the seller MCP shows on the site within a minute. With none of the three set, the same client answers from demo fixtures, for local work only.
- **Own site, own products:** MOVLAEV is a seller site (`connect-market-seller-sites.md`): its own channel, sections, texts and contacts. Its products go on sale there without a review and stay off market.cnt.me unless placed there.
- **Orders:** there is no checkout. The cart is in localStorage; the cart page has WhatsApp and Telegram links that open the owner's chat with the order text.
- **Owner contacts** are runtime variables (`OWNER_WHATSAPP`, `OWNER_TELEGRAM`, phone number or username), because this repository is public. When empty, the links open the messenger's own chat picker.
- **Money** is an integer number of kopecks in our code, never a float.
- **Left out of the MVP:** sign-in, bonuses, city choice, favourites, looks, stores, delivery terms.
- **Photos:** CC0 photos from StockSnap, marked «Фото для примера».
- **Release:** GitHub Actions builds the image on a push that touches `client_site/`; the container runs on Connect Cloud.

## Module contract

```ts
// app/lib/types.ts
export interface CatalogVariant { id: string; size: string; color: string; colorCode: string; priceMinor: number; inStock: boolean }
export interface CatalogProduct {
  id: string; slug: string; name: string; description: string
  categorySlug: string; categoryName: string
  image: string; imagePosition: string; images: string[]
  priceMinor: number; inStock: boolean; samplePhoto: boolean; variants: CatalogVariant[]
}
export interface CatalogCategory { slug: string; name: string; description: string; image: string; count: number }
export interface Catalog { products: CatalogProduct[]; categories: CatalogCategory[] }
export interface CartLine { variantId: string; productSlug: string; name: string; image: string; size: string; color: string; priceMinor: number; quantity: number }
export interface SiteConfig { siteUrl: string; ownerWhatsapp: string; ownerTelegram: string }

// app/lib/catalog.server.ts
export function getCatalog(): Promise<Catalog>            // cached for 60 seconds
// app/lib/config.server.ts
export function getSiteConfig(): SiteConfig
// app/lib/filter.ts  (pure)
export interface CatalogQuery { q: string; sizes: string[]; colors: string[]; sort: 'popular' | 'price_asc' | 'price_desc' }
export function parseQuery(params: URLSearchParams): CatalogQuery   // ?q= &size=M&size=L &color=Чёрный &sort=price_asc
export function filterProducts(products: CatalogProduct[], query: CatalogQuery): CatalogProduct[]
export function facets(products: CatalogProduct[]): { sizes: string[]; colors: { name: string; code: string }[] }
// app/lib/format.ts  (pure)
export function formatPrice(minor: number): string        // 1199900 → "11 999 ₽" (non-breaking spaces)
export function plural(n: number, one: string, few: string, many: string): string
// app/lib/cart.ts
export function useCart(): { lines: CartLine[]; count: number; totalMinor: number; add(line: Omit<CartLine, 'quantity'>): void; setQuantity(variantId: string, quantity: number): void; remove(variantId: string): void; clear(): void }
// app/lib/order-message.ts  (pure)
export function buildOrderMessage(lines: CartLine[], siteUrl: string): string
export function whatsappLink(message: string, phone: string): string
export function telegramLink(message: string, username: string, siteUrl: string): string
// app/lib/seo.ts  (pure)
export function pageMeta(input: { title: string; description: string; url: string; image?: string; noindex?: boolean; jsonLd?: object[] }): MetaDescriptor[]
export function productJsonLd(product: CatalogProduct, siteUrl: string): object
export function breadcrumbJsonLd(items: { name: string; url: string }[]): object
```

Root loader data, available in every route through `useRouteLoaderData('root')`: `{ categories: CatalogCategory[]; config: SiteConfig }`.

Routes: `/`, `/catalog`, `/catalog/:category`, `/product/:slug`, `/cart`, `/robots.txt`, `/sitemap.xml`, `/healthz`, and a catch-all that answers 404.

## Design tokens

Background `#f3f4ef`, ink `#111111`, muted `#76766f`, line `#e3e4de`, card `#fafaf8`, white `#ffffff`, accent `#d62d20`, warning `#a8691b`. Headings Montserrat 600 with −0.04em tracking; text Inter; small labels JetBrains Mono, upper case, 0.12em tracking. Cards and hero have a 24px radius (32px on desktop); chips and main buttons are pills. The brand is the text `MOVLAEV`, Montserrat 800, 0.3em tracking.
