import { describe, expect, it } from 'vitest'
import { pageMeta, productJsonLd } from '~/lib/seo'
import type { CatalogProduct } from '~/lib/types'

const product: CatalogProduct = {
  id: 'prod_demo_1',
  slug: 'pukhovik',
  name: 'Пуховик',
  description: 'Лёгкий пуховик.',
  categorySlug: 'jackets',
  categoryName: 'Куртки',
  image: '/photos/puffer.webp',
  imagePosition: 'center',
  images: ['/photos/puffer.webp', '/photos/leather-man.webp'],
  samplePhoto: false,
  metaTitle: null,
  metaDescription: null,
  priceMinor: 1199900,
  inStock: true,
  variants: [],
}

describe('pageMeta', () => {
  it('sets a canonical link to the page url', () => {
    const meta = pageMeta({ title: 'T', description: 'D', url: 'https://movlaev.ru/catalog' })
    expect(meta).toContainEqual({
      tagName: 'link',
      rel: 'canonical',
      href: 'https://movlaev.ru/catalog',
    })
  })

  it('makes the og:image absolute, falling back to the site og.jpg', () => {
    const fallback = pageMeta({ title: 'T', description: 'D', url: 'https://movlaev.ru/' })
    expect(fallback).toContainEqual({ property: 'og:image', content: 'https://movlaev.ru/og.jpg' })
    const relative = pageMeta({
      title: 'T',
      description: 'D',
      url: 'https://movlaev.ru/',
      image: '/photos/x.webp',
    })
    expect(relative).toContainEqual({
      property: 'og:image',
      content: 'https://movlaev.ru/photos/x.webp',
    })
  })

  it('adds noindex,follow only when asked', () => {
    const hidden = pageMeta({
      title: 'T',
      description: 'D',
      url: 'https://movlaev.ru/cart',
      noindex: true,
    })
    expect(hidden).toContainEqual({ name: 'robots', content: 'noindex,follow' })
    const open = pageMeta({ title: 'T', description: 'D', url: 'https://movlaev.ru/' })
    expect(open.some((item) => 'name' in item && item.name === 'robots')).toBe(false)
  })
})

describe('productJsonLd', () => {
  it('writes the price as a string of rubles with kopecks and absolute images', () => {
    const ld = productJsonLd(product, 'https://movlaev.ru') as {
      offers: { price: string; priceCurrency: string; availability: string }
      image: string[]
    }
    expect(ld.offers.price).toBe('11999.00')
    expect(ld.offers.priceCurrency).toBe('RUB')
    expect(ld.offers.availability).toBe('https://schema.org/InStock')
    expect(ld.image).toEqual([
      'https://movlaev.ru/photos/puffer.webp',
      'https://movlaev.ru/photos/leather-man.webp',
    ])
  })
})
