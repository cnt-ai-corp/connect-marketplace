import { Link, useLoaderData } from 'react-router'
import { ProductCard } from '~/components/product-card'
import { getCatalog } from '~/lib/catalog.server'
import { getSiteConfig } from '~/lib/config.server'
import { pageMeta } from '~/lib/seo'
import { getSite } from '~/lib/site.server'
import type { Route } from './+types/home'

export async function loader() {
  const catalog = await getCatalog()
  return {
    categories: catalog.categories,
    sections: catalog.categories.map((category) => ({
      category,
      products: catalog.products
        .filter((product) => product.categorySlug === category.slug)
        .slice(0, 5),
    })),
    siteUrl: getSiteConfig().siteUrl,
    settings: await getSite(),
  }
}

export function meta({ loaderData }: Route.MetaArgs) {
  if (!loaderData) return []
  const { siteUrl, settings } = loaderData
  return pageMeta({
    title: settings.title || 'MOVLAEV — мужская одежда',
    description:
      settings.description ||
      'Мужская одежда MOVLAEV. Выберите размер и цвет и отправьте заказ в WhatsApp или Telegram.',
    url: `${siteUrl}/`,
    jsonLd: [
      {
        '@context': 'https://schema.org',
        '@type': 'WebSite',
        name: 'MOVLAEV',
        url: `${siteUrl}/`,
        potentialAction: {
          '@type': 'SearchAction',
          target: {
            '@type': 'EntryPoint',
            urlTemplate: `${siteUrl}/catalog?q={search_term_string}`,
          },
          'query-input': 'required name=search_term_string',
        },
      },
    ],
  })
}

const STEPS = [
  'Выберите размер и цвет',
  'Добавьте вещи в корзину',
  'Отправьте список в WhatsApp или Telegram',
]

export default function Home() {
  const { categories, sections, settings } = useLoaderData<typeof loader>()
  const center = categories[1]
  const sides = [categories[0], categories[2]].filter(Boolean)

  return (
    <div className="mx-auto max-w-[1280px] px-4 pb-24 lg:px-8">
      <section className="grid items-center gap-10 pt-6 lg:grid-cols-2 lg:pt-16">
        <div>
          <h1 className="font-display text-[clamp(2.5rem,8vw,5.5rem)] leading-[0.95] font-semibold tracking-[-0.04em]">
            {settings.hero_title || (
              <>
                Добро пожаловать <span className="text-muted">в MOVLAEV</span>
              </>
            )}
          </h1>
          <p className="mt-5 max-w-md text-base text-muted">
            {settings.hero_text ||
              'Мужская одежда. Выберите вещи и отправьте заказ в WhatsApp или Telegram.'}
          </p>
          <div className="mt-8 flex flex-wrap gap-3">
            <Link to="/catalog" className="rounded-full bg-ink px-6 py-3 text-white">
              Каталог →
            </Link>
            <a href="#order" className="rounded-full border border-line bg-white px-6 py-3">
              Как заказать
            </a>
          </div>
        </div>

        <div className="relative h-[380px] lg:h-[460px]">
          {sides.map((category, index) => (
            <Link
              key={category.slug}
              to={`/catalog/${category.slug}`}
              className={`absolute top-8 h-[80%] w-[34%] overflow-hidden rounded-[24px] lg:rounded-[32px] ${index === 0 ? 'left-[2%]' : 'right-[2%]'}`}
            >
              <img src={category.image} alt="" className="h-full w-full object-cover" />
              <span
                className={`absolute bottom-3 rounded-full bg-white/90 px-3 py-1 text-xs font-semibold ${index === 0 ? 'left-3' : 'right-3'}`}
              >
                {category.name}
              </span>
            </Link>
          ))}
          {center && (
            <Link
              to={`/catalog/${center.slug}`}
              className="absolute top-0 left-[30%] z-10 h-full w-[40%] overflow-hidden rounded-[24px] lg:rounded-[32px]"
            >
              <img src={center.image} alt="" className="h-full w-full object-cover" />
              <span className="absolute bottom-3 left-3 rounded-full bg-white/90 px-3 py-1 text-xs font-semibold">
                {center.name}
              </span>
            </Link>
          )}
        </div>
      </section>

      {sections.map(({ category, products }, sectionIndex) => (
        <section key={category.slug} className="mt-16">
          <div className="flex items-end justify-between gap-4">
            <h2 className="font-display text-2xl font-semibold tracking-[-0.04em] lg:text-3xl">
              {category.name}
              <span aria-hidden="true" className="opacity-45">
                .
              </span>
            </h2>
            <Link
              to={`/catalog/${category.slug}`}
              className="shrink-0 text-sm underline underline-offset-4"
            >
              Все {category.count} →
            </Link>
          </div>
          <div className="-mx-4 mt-6 flex snap-x snap-mandatory gap-4 overflow-x-auto px-4 pb-2 lg:mx-0 lg:grid lg:grid-cols-5 lg:gap-6 lg:overflow-visible lg:px-0">
            {products.map((product, index) => (
              <div key={product.id} className="w-[62%] shrink-0 snap-start sm:w-[40%] lg:w-auto">
                <ProductCard product={product} priority={sectionIndex === 0 && index < 2} />
              </div>
            ))}
          </div>
        </section>
      ))}

      <section id="order" className="mt-20 scroll-mt-20">
        <h2 className="font-display text-2xl font-semibold tracking-[-0.04em] lg:text-3xl">
          Как заказать
        </h2>
        <ol className="mt-6 grid gap-4 md:grid-cols-3">
          {STEPS.map((step, index) => (
            <li key={step} className="rounded-[20px] bg-card p-6">
              <span className="font-mono text-[11px] tracking-[0.12em] text-muted uppercase">
                Шаг {index + 1}
              </span>
              <p className="mt-2 font-display text-lg font-semibold">{step}</p>
            </li>
          ))}
        </ol>
      </section>
    </div>
  )
}
