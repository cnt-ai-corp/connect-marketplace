import type { MetaDescriptor } from 'react-router'
import type { CatalogProduct } from '~/lib/types'

const BRAND = 'MOVLAEV'

// Relative picture paths get the site address; absolute ones (the media CDN) stay as they are.
export function absolute(url: string, base: string): string {
  return new URL(url, base).href
}

function minorToRubString(minor: number): string {
  return `${Math.floor(minor / 100)}.${String(minor % 100).padStart(2, '0')}`
}

export function pageMeta(input: {
  title: string
  description: string
  url: string
  image?: string
  noindex?: boolean
  jsonLd?: object[]
}): MetaDescriptor[] {
  const image = absolute(input.image ?? '/og.jpg', input.url)
  const meta: MetaDescriptor[] = [
    { title: input.title },
    { name: 'description', content: input.description },
    { tagName: 'link', rel: 'canonical', href: input.url },
    { property: 'og:type', content: 'website' },
    { property: 'og:locale', content: 'ru_RU' },
    { property: 'og:site_name', content: BRAND },
    { property: 'og:title', content: input.title },
    { property: 'og:description', content: input.description },
    { property: 'og:url', content: input.url },
    { property: 'og:image', content: image },
    { name: 'twitter:card', content: 'summary_large_image' },
  ]
  if (input.noindex) meta.push({ name: 'robots', content: 'noindex,follow' })
  for (const obj of input.jsonLd ?? []) meta.push({ 'script:ld+json': obj } as MetaDescriptor)
  return meta
}

export function productJsonLd(product: CatalogProduct, siteUrl: string): object {
  const url = `${siteUrl}/product/${product.slug}`
  return {
    '@context': 'https://schema.org',
    '@type': 'Product',
    name: product.name,
    description: product.description,
    image: product.images.map((image) => absolute(image, siteUrl)),
    sku: product.id,
    brand: { '@type': 'Brand', name: BRAND },
    offers: {
      '@type': 'Offer',
      price: minorToRubString(product.priceMinor),
      priceCurrency: 'RUB',
      availability: product.inStock
        ? 'https://schema.org/InStock'
        : 'https://schema.org/OutOfStock',
      url,
    },
    url,
  }
}

export function breadcrumbJsonLd(items: { name: string; url: string }[]): object {
  return {
    '@context': 'https://schema.org',
    '@type': 'BreadcrumbList',
    itemListElement: items.map((item, index) => ({
      '@type': 'ListItem',
      position: index + 1,
      name: item.name,
      item: item.url,
    })),
  }
}
