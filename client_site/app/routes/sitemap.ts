import { getCatalog } from '~/lib/catalog.server'
import { getSiteConfig } from '~/lib/config.server'
import { absolute } from '~/lib/seo'

const XML_ENTITIES: Record<string, string> = {
  '&': '&amp;',
  '<': '&lt;',
  '>': '&gt;',
  '"': '&quot;',
  "'": '&apos;',
}

function escapeXml(value: string): string {
  return value.replace(/[&<>"']/g, (char) => XML_ENTITIES[char])
}

export async function loader() {
  const { siteUrl } = getSiteConfig()
  const catalog = await getCatalog()
  const pages = [
    '/',
    '/catalog',
    '/privacy',
    ...catalog.categories.map((category) => `/catalog/${category.slug}`),
  ]
  const urls = pages
    .map((path) => `  <url><loc>${escapeXml(`${siteUrl}${path}`)}</loc></url>`)
    .join('\n')
  const productUrls = catalog.products
    .map((product) => {
      const images = product.images.map(
        (image) =>
          `    <image:image><image:loc>${escapeXml(absolute(image, siteUrl))}</image:loc></image:image>`,
      )
      return [
        '  <url>',
        `    <loc>${escapeXml(`${siteUrl}/product/${product.slug}`)}</loc>`,
        ...images,
        '  </url>',
      ].join('\n')
    })
    .join('\n')
  const body = `<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9" xmlns:image="http://www.google.com/schemas/sitemap-image/1.1">\n${urls}\n${productUrls}\n</urlset>\n`
  return new Response(body, {
    headers: {
      'Content-Type': 'application/xml; charset=utf-8',
      'Cache-Control': 'public, max-age=3600',
    },
  })
}
