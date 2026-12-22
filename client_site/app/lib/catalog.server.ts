import { type Category, createClient, type Product, type Variant } from '@spree/sdk'
import { photoPositions } from '~/lib/demo-data.server'
import { demoFetch } from '~/lib/demo-fetch.server'
import {
  type Catalog,
  type CatalogCategory,
  type CatalogProduct,
  type CatalogVariant,
  SAMPLE_PHOTO_ALT,
} from '~/lib/types'

const CACHE_MS = 60_000
let cache: { value: Catalog; expiresAt: number } | null = null

type ProductMedia = NonNullable<Product['media']>[number]

export interface MarketEnv {
  apiUrl: string
  publishableKey: string
  sellerId: string
}

// The live site needs all three variables; none of them means the demo catalog.
export function marketMode(): MarketEnv | null {
  const apiUrl = process.env.MARKET_API_URL ?? ''
  const publishableKey = process.env.MARKET_PUBLISHABLE_KEY ?? ''
  const sellerId = process.env.MARKET_SELLER_ID ?? ''
  const count = [apiUrl, publishableKey, sellerId].filter(Boolean).length
  if (count === 0) return null
  if (count < 3) {
    throw new Error('Set MARKET_API_URL, MARKET_PUBLISHABLE_KEY and MARKET_SELLER_ID together')
  }
  return { apiUrl, publishableKey, sellerId }
}

export function storeClient(market: MarketEnv | null) {
  return createClient({
    baseUrl: market ? market.apiUrl : 'https://demo.invalid',
    publishableKey: market ? market.publishableKey : 'demo',
    locale: 'ru',
    currency: 'RUB',
    country: 'RU',
    ...(market ? {} : { fetch: demoFetch }),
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

function imageName(url: string): string {
  return (url.split('/').pop() ?? '').replace(/\.[^.]+$/, '')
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
function imagePosition(media: ProductMedia | undefined, image: string): string {
  const x = media?.focal_point_x
  const y = media?.focal_point_y
  if (typeof x === 'number' && typeof y === 'number') {
    return `${Math.round(x * 100)}% ${Math.round(y * 100)}%`
  }
  return photoPositions[imageName(image)] ?? 'center'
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
    imagePosition: imagePosition(mainMedia, image),
    images: images.length ? images : [image],
    samplePhoto: mainMedia?.alt === SAMPLE_PHOTO_ALT,
    metaTitle: product.meta_title ?? null,
    metaDescription: product.meta_description ?? null,
    priceMinor,
    inStock: variants.some((variant) => variant.inStock),
    variants,
  }
}

async function loadCatalog(): Promise<Catalog> {
  const market = marketMode()
  const client = storeClient(market)

  const rawProducts: Product[] = []
  for (let page = 1, pages = 1; page <= pages; page++) {
    const response = await client.products.list({
      page,
      limit: 100,
      expand: ['variants', 'media', 'categories'],
      ...(market ? { q: { seller_id_eq: market.sellerId } } : {}),
    })
    rawProducts.push(...response.data)
    pages = response.meta.pages
  }

  const sellerId = market?.sellerId
  const products = rawProducts
    .filter((product) => !sellerId || product.seller_id === sellerId)
    .map(toProduct)
    .filter((product) => product.priceMinor > 0)

  const categoriesResponse = await client.categories.list({ limit: 100 })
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

export async function getCatalog(): Promise<Catalog> {
  const now = Date.now()
  if (cache && cache.expiresAt > now) return cache.value
  try {
    const value = await loadCatalog()
    cache = { value, expiresAt: now + CACHE_MS }
    return value
  } catch (error) {
    if (cache) return cache.value
    throw error
  }
}
