import { data, Link, NavLink, useLoaderData, useLocation } from 'react-router'
import { CategoryHero } from '~/components/category-hero'
import { Filters } from '~/components/filters'
import { ProductCard } from '~/components/product-card'
import { getCatalog } from '~/lib/catalog.server'
import { getSiteConfig } from '~/lib/config.server'
import { facets, filterProducts, parseQuery } from '~/lib/filter'
import { breadcrumbJsonLd, pageMeta } from '~/lib/seo'
import type { Route } from './+types/catalog'

export async function loader({ params, request }: Route.LoaderArgs) {
  const catalog = await getCatalog()
  const url = new URL(request.url)
  const query = parseQuery(url.searchParams)
  const category = params.category
    ? catalog.categories.find((item) => item.slug === params.category)
    : undefined
  if (params.category && !category) throw data(null, { status: 404 })

  const scoped = category
    ? catalog.products.filter((product) => product.categorySlug === category.slug)
    : catalog.products
  const { sizes, colors } = facets(scoped)
  return {
    products: filterProducts(scoped, query),
    category: category ?? null,
    categories: catalog.categories,
    total: scoped.filter((product) => product.inStock).length,
    sizes,
    colors,
    query,
    siteUrl: getSiteConfig().siteUrl,
  }
}

export function meta({ loaderData, location }: Route.MetaArgs) {
  if (!loaderData) return []
  const { category, query, siteUrl } = loaderData
  const params = new URLSearchParams(location.search)
  const filtered = Boolean(
    query.q || query.sizes.length || query.colors.length || params.has('sort'),
  )
  const name = category ? category.name : 'Каталог'
  const home = { name: 'Главная', url: `${siteUrl}/` }
  const catalogCrumb = { name: 'Каталог', url: `${siteUrl}/catalog` }
  const crumbs = category
    ? [home, catalogCrumb, { name: category.name, url: `${siteUrl}/catalog/${category.slug}` }]
    : [home, catalogCrumb]
  return pageMeta({
    title: category?.metaTitle || `${name} — купить мужскую одежду | MOVLAEV`,
    description:
      category?.metaDescription ||
      category?.description ||
      'Мужская одежда MOVLAEV. Выберите размер и цвет и отправьте заказ в WhatsApp или Telegram.',
    url: `${siteUrl}${location.pathname}`,
    image: category?.image,
    noindex: filtered,
    jsonLd: [breadcrumbJsonLd(crumbs)],
  })
}

export default function Catalog() {
  const { products, category, categories, total, sizes, colors, query } =
    useLoaderData<typeof loader>()
  const { pathname } = useLocation()

  const heroTitle = category ? category.name : query.q ? `Поиск: ${query.q}` : 'Каталог'
  const heroImage = category ? category.image : '/photos/leather-rail.webp'

  return (
    <div className="mx-auto max-w-[1280px] px-4 pt-4 pb-24 lg:px-8 lg:pt-8">
      <nav
        aria-label="Хлебные крошки"
        className="font-mono text-[11px] tracking-[0.12em] text-muted uppercase"
      >
        <Link to="/" className="hover:text-ink">
          Главная
        </Link>
        {' / '}
        <Link to="/catalog" className="hover:text-ink">
          Каталог
        </Link>
        {category && (
          <>
            {' / '}
            <span aria-current="page" className="text-ink">
              {category.name}
            </span>
          </>
        )}
      </nav>

      <div className="mt-4">
        <CategoryHero title={heroTitle} count={total} image={heroImage} position="center" />
      </div>
      {category?.description && (
        <p className="mt-4 max-w-2xl text-sm leading-6 text-muted">{category.description}</p>
      )}

      <nav
        aria-label="Категории"
        className="-mx-4 mt-6 flex gap-2 overflow-x-auto px-4 pb-1 [scrollbar-width:none]"
      >
        <NavLink
          to="/catalog"
          end
          className={({ isActive }) =>
            `shrink-0 rounded-full border px-4 py-2 text-sm ${isActive ? 'border-ink bg-ink text-white' : 'border-line bg-white'}`
          }
        >
          Все
        </NavLink>
        {categories.map((item) => (
          <NavLink
            key={item.slug}
            to={`/catalog/${item.slug}`}
            className={({ isActive }) =>
              `shrink-0 rounded-full border px-4 py-2 text-sm ${isActive ? 'border-ink bg-ink text-white' : 'border-line bg-white'}`
            }
          >
            {item.name}
          </NavLink>
        ))}
      </nav>

      <div className="mt-6 lg:grid lg:grid-cols-[260px_1fr] lg:items-start lg:gap-10">
        <Filters sizes={sizes} colors={colors} query={query} />

        <div className="mt-8 lg:mt-0">
          {products.length > 0 ? (
            <div className="grid grid-cols-2 gap-x-3 gap-y-8 md:grid-cols-3 xl:grid-cols-4">
              {products.map((product, index) => (
                <ProductCard key={product.id} product={product} priority={index < 4} />
              ))}
            </div>
          ) : (
            <div className="rounded-[24px] bg-card p-8 text-center">
              <p className="font-display text-xl font-semibold">Ничего не нашлось</p>
              <Link
                to={pathname}
                className="mt-4 inline-block text-sm underline underline-offset-4"
              >
                Сбросить фильтры
              </Link>
            </div>
          )}
        </div>
      </div>
    </div>
  )
}
