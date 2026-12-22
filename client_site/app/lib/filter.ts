import type { CatalogProduct } from '~/lib/types'

export interface CatalogQuery {
  q: string
  sizes: string[]
  colors: string[]
  sort: 'popular' | 'price_asc' | 'price_desc'
}

const SORTS = ['popular', 'price_asc', 'price_desc'] as const
const LETTER_SIZES = ['S', 'M', 'L', 'XL', '2XL', '3XL']

function normalize(value: string): string {
  return value.toLowerCase().replace(/ё/g, 'е').trim()
}

export function parseQuery(params: URLSearchParams): CatalogQuery {
  const sort = params.get('sort') as CatalogQuery['sort'] | null
  return {
    q: (params.get('q') ?? '').trim(),
    sizes: params.getAll('size').filter(Boolean),
    colors: params.getAll('color').filter(Boolean),
    sort: sort && (SORTS as readonly string[]).includes(sort) ? sort : 'popular',
  }
}

export function filterProducts(products: CatalogProduct[], query: CatalogQuery): CatalogProduct[] {
  const q = normalize(query.q)
  const result = products.filter((product) => {
    if (q) {
      const haystack = [product.name, product.categoryName, ...product.variants.map((v) => v.color)]
      if (!haystack.some((text) => normalize(text).includes(q))) return false
    }
    if (query.sizes.length === 0 && query.colors.length === 0) return true
    return product.variants.some(
      (variant) =>
        variant.inStock &&
        (query.sizes.length === 0 || query.sizes.includes(variant.size)) &&
        (query.colors.length === 0 || query.colors.includes(variant.color)),
    )
  })

  if (query.sort === 'price_asc') return [...result].sort((a, b) => a.priceMinor - b.priceMinor)
  if (query.sort === 'price_desc') return [...result].sort((a, b) => b.priceMinor - a.priceMinor)
  return result
}

function sizeRank(size: string): [number, number, string] {
  const letterIndex = LETTER_SIZES.indexOf(size)
  if (letterIndex !== -1) return [0, letterIndex, size]
  const numeric = Number(size)
  if (size !== '' && Number.isFinite(numeric)) return [1, numeric, size]
  return [2, 0, size]
}

export function facets(products: CatalogProduct[]): {
  sizes: string[]
  colors: { name: string; code: string }[]
} {
  const sizes = new Set<string>()
  const colors = new Map<string, { name: string; code: string }>()
  for (const product of products) {
    for (const variant of product.variants) {
      if (variant.size) sizes.add(variant.size)
      if (variant.color && !colors.has(variant.color)) {
        colors.set(variant.color, { name: variant.color, code: variant.colorCode })
      }
    }
  }
  const sortedSizes = [...sizes].sort((a, b) => {
    const [ga, ra, sa] = sizeRank(a)
    const [gb, rb, sb] = sizeRank(b)
    return ga - gb || ra - rb || sa.localeCompare(sb)
  })
  return { sizes: sortedSizes, colors: [...colors.values()] }
}
