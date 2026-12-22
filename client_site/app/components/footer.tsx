import { Link, useRouteLoaderData } from 'react-router'
import type { CatalogCategory, SiteConfig, SiteSettings } from '~/lib/types'

type RootData = { categories: CatalogCategory[]; config: SiteConfig; settings: SiteSettings }

function instagramUrl(value: string): string {
  if (/^https?:\/\//.test(value)) return value
  return `https://instagram.com/${value.replace(/^@/, '')}`
}

export function Footer() {
  const root = useRouteLoaderData<RootData>('root')
  const categories = root?.categories ?? []
  const settings = root?.settings ?? {}

  return (
    <footer className="mt-16 border-line border-t bg-card pb-[160px] lg:pb-0">
      <div className="mx-auto flex max-w-[1280px] flex-col gap-6 px-4 py-10 lg:flex-row lg:items-start lg:justify-between lg:px-8">
        <Link to="/" className="font-display text-lg font-extrabold tracking-[0.3em]">
          MOVLAEV
        </Link>
        <nav aria-label="Категории в подвале" className="flex flex-wrap gap-x-6 gap-y-2 text-sm">
          {categories.map((category) => (
            <Link
              key={category.slug}
              to={`/catalog/${category.slug}`}
              className="text-muted hover:text-ink"
            >
              {category.name}
            </Link>
          ))}
        </nav>
        {(settings.address || settings.working_hours || settings.instagram) && (
          <div className="flex flex-col gap-1 text-sm text-muted">
            {settings.address && <p>{settings.address}</p>}
            {settings.working_hours && <p>{settings.working_hours}</p>}
            {settings.instagram && (
              <a
                href={instagramUrl(settings.instagram)}
                target="_blank"
                rel="noopener noreferrer"
                className="hover:text-ink"
              >
                Instagram
              </a>
            )}
          </div>
        )}
      </div>
      <p className="mx-auto flex max-w-[1280px] flex-wrap gap-x-6 gap-y-2 px-4 pb-10 font-mono text-xs uppercase tracking-[0.12em] text-muted lg:px-8">
        <span>© {new Date().getFullYear()} MOVLAEV</span>
        <Link to="/privacy" className="hover:text-ink">
          Политика конфиденциальности
        </Link>
      </p>
    </footer>
  )
}
