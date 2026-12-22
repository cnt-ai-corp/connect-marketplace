import { existsSync } from 'node:fs'
import { join } from 'node:path'
import { afterEach, beforeAll, describe, expect, it, vi } from 'vitest'
import { getCatalog } from '~/lib/catalog.server'
import { formatPrice } from '~/lib/format'

beforeAll(() => {
  delete process.env.MARKET_API_URL
  delete process.env.MARKET_PUBLISHABLE_KEY
  delete process.env.MARKET_SELLER_ID
})

describe('getCatalog without env (demo fixtures)', () => {
  it('returns 20 products in 5 categories', async () => {
    const catalog = await getCatalog()
    expect(catalog.products).toHaveLength(20)
    expect(catalog.categories).toHaveLength(5)
  })

  it('gives every product variants, a photo and a positive price with unique slugs', async () => {
    const { products } = await getCatalog()
    for (const product of products) {
      expect(product.variants.length).toBeGreaterThan(0)
      expect(product.image).not.toBe('')
      expect(product.priceMinor).toBeGreaterThan(0)
    }
    expect(new Set(products.map((p) => p.slug)).size).toBe(products.length)
  })

  it('shows colors and sizes by their label, never by the internal name', async () => {
    const { products } = await getCatalog()
    const variants = products.flatMap((product) => product.variants)
    for (const variant of variants) {
      expect(variant.color.startsWith('color-')).toBe(false)
    }
    const fleece = products.find((product) => product.name === 'Флисовая куртка на молнии')
    expect(fleece?.variants.some((variant) => variant.color === 'Серый')).toBe(true)
    expect(variants.some((variant) => variant.size === 'L')).toBe(true)
  })

  it('has a file in public for every image', async () => {
    const { products } = await getCatalog()
    const publicDir = join(process.cwd(), 'public')
    for (const product of products) {
      for (const image of product.images) {
        expect(existsSync(join(publicDir, image))).toBe(true)
      }
    }
  })

  it('marks every demo photo as a sample photo', async () => {
    const { products } = await getCatalog()
    expect(products.every((product) => product.samplePhoto)).toBe(true)
  })
})

const SELLER = 'sel_test'
const PAGE = {
  page: 1,
  limit: 100,
  count: 0,
  pages: 1,
  from: 1,
  to: 0,
  in: 0,
  previous: null,
  next: null,
}

function apiProduct(id: string, sellerId: string, extra: Record<string, unknown> = {}) {
  return {
    id,
    name: `Товар ${id}`,
    slug: id,
    description: 'Описание',
    seller_id: sellerId,
    price: { id: `price_${id}`, currency: 'RUB', amount: '1500.00', compare_at_amount: null },
    primary_media: null,
    media: [],
    thumbnail_url: null,
    variants: [
      {
        id: `variant_${id}`,
        in_stock: true,
        price: { amount: '1500.00' },
        option_values: [],
      },
    ],
    categories: [{ name: 'Куртки', permalink: 'root-code/jackets', is_root: false }],
    ...extra,
  }
}

function listResponse(items: unknown[]) {
  return Response.json({ data: items, meta: { ...PAGE, count: items.length, to: items.length } })
}

function stubMarket(products: () => unknown[], categories: unknown[] = []) {
  const fetchMock = vi.fn(async (input: RequestInfo | URL) => {
    const url = String(input)
    if (url.includes('/categories')) return listResponse(categories)
    return listResponse(products())
  })
  vi.stubGlobal('fetch', fetchMock)
  return fetchMock
}

async function freshCatalog() {
  vi.resetModules()
  const module = await import('~/lib/catalog.server')
  return module.getCatalog()
}

function setMarketEnv() {
  vi.stubEnv('MARKET_API_URL', 'https://market.test')
  vi.stubEnv('MARKET_PUBLISHABLE_KEY', 'pk_test')
  vi.stubEnv('MARKET_SELLER_ID', SELLER)
}

describe('getCatalog in live mode', () => {
  afterEach(() => {
    vi.unstubAllEnvs()
    vi.unstubAllGlobals()
    vi.useRealTimers()
  })

  it('asks the API only for the seller products and drops a foreign one', async () => {
    setMarketEnv()
    const fetchMock = stubMarket(() => [
      apiProduct('mine', SELLER),
      apiProduct('theirs', 'sel_other'),
    ])
    const catalog = await freshCatalog()
    const requested = decodeURIComponent(String(fetchMock.mock.calls[0][0]))
    expect(requested).toContain('q[seller_id_eq]=sel_test')
    expect(catalog.products.map((product) => product.slug)).toEqual(['mine'])
  })

  it('keeps a product without a category, with empty category fields', async () => {
    setMarketEnv()
    stubMarket(() => [apiProduct('loose', SELLER, { categories: [] })])
    const catalog = await freshCatalog()
    expect(catalog.products).toHaveLength(1)
    expect(catalog.products[0].categorySlug).toBe('')
    expect(catalog.products[0].categoryName).toBe('')
  })

  it('throws when only some of the three variables are set', async () => {
    vi.stubEnv('MARKET_API_URL', 'https://market.test')
    vi.stubEnv('MARKET_PUBLISHABLE_KEY', '')
    vi.stubEnv('MARKET_SELLER_ID', '')
    stubMarket(() => [])
    await expect(freshCatalog()).rejects.toThrow(
      'Set MARKET_API_URL, MARKET_PUBLISHABLE_KEY and MARKET_SELLER_ID together',
    )
  })

  it('sets samplePhoto only for the sample alt text and turns focal points into percentages', async () => {
    setMarketEnv()
    const sample = {
      id: 'm1',
      alt: 'Фото для примера',
      large_url: 'https://cdn.market.test/a.webp',
      focal_point_x: 0.25,
      focal_point_y: 0.8,
    }
    const own = { id: 'm2', alt: 'Наше фото', large_url: 'https://cdn.market.test/b.webp' }
    stubMarket(() => [
      apiProduct('sample', SELLER, { primary_media: sample, media: [sample] }),
      apiProduct('own', SELLER, { primary_media: own, media: [own] }),
    ])
    const catalog = await freshCatalog()
    const sampleProduct = catalog.products.find((product) => product.slug === 'sample')
    const ownProduct = catalog.products.find((product) => product.slug === 'own')
    expect(sampleProduct?.samplePhoto).toBe(true)
    expect(sampleProduct?.imagePosition).toBe('25% 80%')
    expect(ownProduct?.samplePhoto).toBe(false)
  })

  it('takes the SEO texts from the API and leaves them null when absent', async () => {
    setMarketEnv()
    stubMarket(
      () => [
        apiProduct('seo', SELLER, { meta_title: 'Куртка — купить', meta_description: 'Тёплая' }),
        apiProduct('plain', SELLER, { meta_title: null, meta_description: null }),
      ],
      [
        {
          name: 'Куртки',
          permalink: 'root-code/jackets',
          is_root: false,
          description: 'Про куртки',
          meta_title: 'Куртки',
          meta_description: null,
        },
      ],
    )
    const catalog = await freshCatalog()
    const seo = catalog.products.find((product) => product.slug === 'seo')
    const plain = catalog.products.find((product) => product.slug === 'plain')
    expect(seo?.metaTitle).toBe('Куртка — купить')
    expect(seo?.metaDescription).toBe('Тёплая')
    expect(plain?.metaTitle).toBeNull()
    expect(catalog.categories[0].metaTitle).toBe('Куртки')
    expect(catalog.categories[0].description).toBe('Про куртки')
  })

  it('removes a product that the API no longer returns once the cache expires', async () => {
    setMarketEnv()
    vi.useFakeTimers({ toFake: ['Date'] })
    let items = [apiProduct('stays', SELLER), apiProduct('goes', SELLER)]
    stubMarket(() => items)
    vi.resetModules()
    const { getCatalog: load } = await import('~/lib/catalog.server')
    expect((await load()).products).toHaveLength(2)

    items = [apiProduct('stays', SELLER)]
    vi.setSystemTime(Date.now() + 61_000)
    const after = await load()
    expect(after.products.map((product) => product.slug)).toEqual(['stays'])
  })
})

describe('live catalog in the page and sitemap', () => {
  afterEach(() => {
    vi.unstubAllEnvs()
    vi.unstubAllGlobals()
  })

  it('keeps an absolute picture address as it is in the sitemap', async () => {
    setMarketEnv()
    const media = { id: 'm1', alt: 'Наше', large_url: 'https://cdn.market.test/a.webp' }
    stubMarket(() => [apiProduct('pic', SELLER, { primary_media: media, media: [media] })])
    vi.resetModules()
    const { loader } = await import('~/routes/sitemap')
    const response = await loader()
    const xml = await response.text()
    expect(xml).toContain('<image:loc>https://cdn.market.test/a.webp</image:loc>')
    expect(xml).not.toContain('movlaev.ru/https://')
  })

  it('uses the API title for the product page, and the generated one without it', async () => {
    const { meta } = await import('~/routes/product')
    const base = {
      id: 'p1',
      slug: 'pic',
      name: 'Пуховик',
      description: 'Тёплый',
      categorySlug: 'jackets',
      categoryName: 'Куртки',
      image: '/photos/a.webp',
      imagePosition: 'center',
      images: ['/photos/a.webp'],
      samplePhoto: false,
      metaTitle: null,
      metaDescription: null,
      priceMinor: 150000,
      inStock: true,
      variants: [],
    }
    const generated = meta({
      loaderData: { product: base, related: [], siteUrl: 'https://movlaev.ru' },
    } as never)
    expect(generated).toContainEqual({
      title: `Пуховик — купить за ${formatPrice(150000)} | MOVLAEV`,
    })

    const seo = meta({
      loaderData: {
        product: { ...base, metaTitle: 'Пуховик от производителя' },
        related: [],
        siteUrl: 'https://movlaev.ru',
      },
    } as never)
    expect(seo).toContainEqual({ title: 'Пуховик от производителя' })
  })
})
