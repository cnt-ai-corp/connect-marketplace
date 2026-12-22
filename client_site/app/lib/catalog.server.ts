import { type Category, createClient, type Product, type Variant } from '@spree/sdk'
import { createSwrCache } from '~/lib/swr-cache.server'
import {
  type Catalog,
  type CatalogCategory,
  type CatalogProduct,
  type CatalogVariant,
  SAMPLE_PHOTO_ALT,
} from '~/lib/types'

export const CACHE_FRESH_MS = 30_000
export const CACHE_RETRY_MS = 10_000

type ProductMedia = NonNullable<Product['media']>[number]

export interface MarketEnv {
  apiUrl: string
  publishableKey: string
  sellerId: string
}

// The site shows only the marketplace's products, so all three variables are required.
export function marketEnv(): MarketEnv {
  const apiUrl = (process.env.MARKET_API_URL ?? '').trim()
  const publishableKey = (process.env.MARKET_PUBLISHABLE_KEY ?? '').trim()
  const sellerId = (process.env.MARKET_SELLER_ID ?? '').trim()
  if (!apiUrl || !publishableKey || !sellerId) {
    throw new Error('Set MARKET_API_URL, MARKET_PUBLISHABLE_KEY and MARKET_SELLER_ID')
  }
  return { apiUrl, publishableKey, sellerId }
}

export function storeClient(market: MarketEnv, fetchImpl?: typeof fetch) {
  return createClient({
    baseUrl: market.apiUrl,
    publishableKey: market.publishableKey,
    locale: 'ru',
    currency: 'RUB',
    country: 'RU',
    ...(fetchImpl ? { fetch: fetchImpl } : {}),
  })
}

function toMinor(amount: string | null | undefined): number {
  const match = /^(\d+)(?:\.(\d+))?$/.exec((amount ?? '').trim())
  if (!match) return 0
  const fraction = (match[2] ?? '').padEnd(2, '0').slice(0, 2)
  return Number(match[1]) * 100 + Number(fraction)
}

function slugOf(permalink: string): string {
  return permalink.split('/').pop() ?? ''
}

function optionValue(variant: Variant, type: 'size' | 'color') {
  return variant.option_values.find((value) => value.option_type_name === type)
}

function shownName(value: { name: string; label?: string } | undefined): string {
  return value?.label || value?.name || ''
}

function toVariant(variant: Variant, fallbackPriceMinor: number): CatalogVariant {
  const color = optionValue(variant, 'color')
  return {
    id: variant.id,
    size: shownName(optionValue(variant, 'size')),
    color: shownName(color),
    colorCode: color?.color_code ?? '',
    priceMinor: toMinor(variant.price?.amount) || fallbackPriceMinor,
    inStock: variant.in_stock,
  }
}

// The API keeps focal points as 0–1 fractions of the image (spree/api media serializer).
function imagePosition(media: ProductMedia | undefined): string {
  const x = media?.focal_point_x
  const y = media?.focal_point_y
  if (typeof x === 'number' && typeof y === 'number') {
    return `${Math.round(x * 100)}% ${Math.round(y * 100)}%`
  }
  return 'center'
}

function toProduct(product: Product): CatalogProduct {
  // A product without a type has no category; it still belongs in «Все», search and its own page.
  const category = product.categories?.find((item: Category) => !item.is_root)
  const mainMedia = product.primary_media ?? product.media?.[0]

  const images = (product.media ?? [])
    .map((media) => media.large_url)
    .filter((url): url is string => Boolean(url))
  const image = product.primary_media?.large_url ?? images[0] ?? product.thumbnail_url ?? ''
  const priceMinor = toMinor(product.price?.amount)
  const variants = (product.variants ?? []).map((variant) => toVariant(variant, priceMinor))

  return {
    id: product.id,
    slug: product.slug,
    name: product.name,
    description: product.description ?? '',
    categorySlug: category ? slugOf(category.permalink) : '',
    categoryName: category?.name ?? '',
    image,
    imagePosition: imagePosition(mainMedia),
    images: images.length ? images : [image],
    samplePhoto: mainMedia?.alt === SAMPLE_PHOTO_ALT,
    metaTitle: product.meta_title ?? null,
    metaDescription: product.meta_description ?? null,
    priceMinor,
    inStock: variants.some((variant) => variant.inStock),
    variants,
  }
}

async function loadProducts(client: ReturnType<typeof storeClient>, sellerId: string) {
  const products: Product[] = []
  for (let page = 1, pages = 1; page <= pages; page++) {
    const response = await client.products.list({
      page,
      limit: 100,
      expand: ['variants', 'media', 'categories'],
      q: { seller_id_eq: sellerId },
    })
    products.push(...response.data)
    pages = response.meta.pages
  }
  return products
}

async function loadCatalog(): Promise<Catalog> {
  const market = marketEnv()
  const client = storeClient(market)

  const [rawProducts, categoriesResponse] = await Promise.all([
    loadProducts(client, market.sellerId),
    client.categories.list({ limit: 100 }),
  ])

  const products = rawProducts
    .filter((product) => product.seller_id === market.sellerId)
    .map(toProduct)
    .filter((product) => product.priceMinor > 0)

  const categories: CatalogCategory[] = []
  for (const category of categoriesResponse.data) {
    if (category.is_root) continue
    const slug = slugOf(category.permalink)
    const count = products.filter((product) => product.categorySlug === slug).length
    if (count === 0) continue
    categories.push({
      slug,
      name: category.name,
      description: category.description ?? '',
      image:
        category.square_image_url ??
        category.image_url ??
        products.find((p) => p.categorySlug === slug)?.image ??
        '',
      count,
      metaTitle: category.meta_title ?? null,
      metaDescription: category.meta_description ?? null,
    })
  }

  return { products, categories }
}

const catalogCache = createSwrCache<Catalog>({
  load: loadCatalog,
  freshMs: CACHE_FRESH_MS,
  retryMs: CACHE_RETRY_MS,
})

export function getCatalog(): Promise<Catalog> {
  return catalogCache.get()
}
