import { getSiteConfig } from '~/lib/config.server'

export function loader() {
  const { siteUrl } = getSiteConfig()
  const body = [
    'User-agent: *',
    'Disallow: /cart',
    'Allow: /',
    '',
    `Sitemap: ${siteUrl}/sitemap.xml`,
    '',
  ].join('\n')
  return new Response(body, {
    headers: {
      'Content-Type': 'text/plain; charset=utf-8',
      'Cache-Control': 'public, max-age=3600',
    },
  })
}
