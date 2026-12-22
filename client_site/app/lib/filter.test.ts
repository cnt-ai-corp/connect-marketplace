import { describe, expect, it } from 'vitest'
import { facets, filterProducts, parseQuery } from '~/lib/filter'
import type { CatalogProduct, CatalogVariant } from '~/lib/types'

function variant(size: string, color: string, inStock = true): CatalogVariant {
  return {
    id: `v-${size}-${color}`,
    size,
    color,
    colorCode: '#000000',
    priceMinor: 100000,
    inStock,
  }
}

function product(
  slug: string,
  name: string,
  priceMinor: number,
  variants: CatalogVariant[],
): CatalogProduct {
  return {
    id: `prod-${slug}`,
    slug,
    name,
    description: '',
    categorySlug: 'jackets',
    categoryName: 'Куртки',
    image: '/photos/puffer.webp',
    imagePosition: 'center',
    images: ['/photos/puffer.webp'],
    samplePhoto: false,
    metaTitle: null,
    metaDescription: null,
    priceMinor,
    inStock: variants.some((v) => v.inStock),
    variants,
  }
}

const products = [
  product('pukhovik', 'Пуховик', 1799900, [variant('M', 'Чёрный'), variant('L', 'Оливковый')]),
  product('kurtka', 'Кожаная ЁЛКА куртка', 2499900, [
    variant('S', 'Чёрный', false),
    variant('M', 'Чёрный'),
  ]),
  product('futbolka', 'Футболка', 199900, [variant('2XL', 'Белый'), variant('XL', 'Белый')]),
]

const query = (search: string) => parseQuery(new URLSearchParams(search))

describe('filterProducts', () => {
  it('searches names case-insensitively and treats ё as е', () => {
    expect(filterProducts(products, query('q=елка')).map((p) => p.slug)).toEqual(['kurtka'])
    expect(filterProducts(products, query('q=ПУХ')).map((p) => p.slug)).toEqual(['pukhovik'])
  })

  it('matches size and colour only when both are in one variant', () => {
    expect(filterProducts(products, query('size=L&color=Чёрный'))).toEqual([])
    expect(filterProducts(products, query('size=M&color=Чёрный')).map((p) => p.slug)).toEqual([
      'pukhovik',
      'kurtka',
    ])
  })

  it('ignores variants that are out of stock', () => {
    expect(filterProducts(products, query('size=S&color=Чёрный'))).toEqual([])
  })

  it('sorts by price and keeps the original order for popular', () => {
    expect(filterProducts(products, query('sort=price_asc')).map((p) => p.slug)).toEqual([
      'futbolka',
      'pukhovik',
      'kurtka',
    ])
    expect(filterProducts(products, query('sort=price_desc')).map((p) => p.slug)).toEqual([
      'kurtka',
      'pukhovik',
      'futbolka',
    ])
    expect(filterProducts(products, query('sort=popular')).map((p) => p.slug)).toEqual([
      'pukhovik',
      'kurtka',
      'futbolka',
    ])
  })

  it('orders facet sizes as letters first, then numbers', () => {
    const sized = [
      product('a', 'A', 100, [
        variant('46', 'Белый'),
        variant('2XL', 'Белый'),
        variant('S', 'Белый'),
        variant('10', 'Белый'),
      ]),
    ]
    expect(facets(sized).sizes).toEqual(['S', '2XL', '10', '46'])
  })
})
