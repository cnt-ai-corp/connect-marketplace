import { useEffect, useRef, useState } from 'react'
import { data, Link } from 'react-router'
import { InstallmentCalculator } from '~/components/installment-calculator'
import { VariantPicker } from '~/components/variant-picker'
import { useCart } from '~/lib/cart'
import { getCatalog } from '~/lib/catalog.server'
import { getSiteConfig } from '~/lib/config.server'
import { formatPrice } from '~/lib/format'
import { installmentAvailable, readPreviewCode } from '~/lib/installment.server'
import { breadcrumbJsonLd, pageMeta, productJsonLd } from '~/lib/seo'
import type { CatalogProduct, CatalogVariant } from '~/lib/types'
import type { Route } from './+types/product'

const RELATED_LIMIT = 4
const ADDED_MS = 2000
// Same wait as the cart: a slow installment check counts as not available.
const INSTALLMENT_WAIT_MS = 1500

export async function loader({ params, request }: Route.LoaderArgs) {
  const catalog = await getCatalog()
  const product = catalog.products.find((item) => item.slug === params.slug)
  if (!product) throw data(null, { status: 404 })

  const related = product.categorySlug
    ? catalog.products
        .filter((item) => item.categorySlug === product.categorySlug && item.id !== product.id)
        .slice(0, RELATED_LIMIT)
    : []

  // A test buyer's page is never stored by a cache, so the shared cache cannot show it to others.
  const preview = readPreviewCode(request)
  let timer: ReturnType<typeof setTimeout> | undefined
  const installment = await Promise.race([
    installmentAvailable(preview),
    new Promise<boolean>((resolve) => {
      timer = setTimeout(() => resolve(false), INSTALLMENT_WAIT_MS)
    }),
  ]).finally(() => clearTimeout(timer))
  const page = { product, related, siteUrl: getSiteConfig().siteUrl, installment }
  if (!preview) return page
  return data(page, { headers: { 'Cache-Control': 'private, no-store' } })
}

// Route headers come from the loader's headers only when this export passes them on.
export function headers({ loaderHeaders }: { loaderHeaders: Headers }) {
  const cacheControl = loaderHeaders.get('Cache-Control')
  return cacheControl ? { 'Cache-Control': cacheControl } : {}
}

export function meta({ loaderData }: Route.MetaArgs) {
  if (!loaderData) return []
  const { product, siteUrl } = loaderData
  const url = `${siteUrl}/product/${product.slug}`
  const price = formatPrice(product.priceMinor)
  const category = product.categorySlug
    ? [{ name: product.categoryName, url: `${siteUrl}/catalog/${product.categorySlug}` }]
    : []
  return pageMeta({
    title: product.metaTitle || `${product.name} — купить за ${price} | MOVLAEV`,
    description: product.metaDescription || product.description.slice(0, 160),
    url,
    image: product.image,
    jsonLd: [
      productJsonLd(product, siteUrl),
      breadcrumbJsonLd([
        { name: 'Главная', url: siteUrl },
        ...category,
        { name: product.name, url },
      ]),
    ],
  })
}

function firstColor(variants: CatalogVariant[]): string {
  return (variants.find((variant) => variant.inStock) ?? variants[0])?.color ?? ''
}

function sizeOf(variants: CatalogVariant[]): string[] {
  return [...new Set(variants.map((variant) => variant.size).filter(Boolean))]
}

function ProductView({
  product,
  related,
  installment,
}: {
  product: CatalogProduct
  related: CatalogProduct[]
  installment: boolean
}) {
  const { variants } = product
  const sizes = sizeOf(variants)
  const needsSize = sizes.length > 0
  const [color, setColor] = useState(() => firstColor(variants))
  const [size, setSize] = useState(() => (sizes.length === 1 ? sizes[0] : ''))
  const [sizeError, setSizeError] = useState(false)
  const [added, setAdded] = useState(false)
  const [photo, setPhoto] = useState(0)
  const sizesRef = useRef<HTMLDivElement>(null)
  const { add } = useCart()

  useEffect(() => {
    if (!added) return
    const timer = window.setTimeout(() => setAdded(false), ADDED_MS)
    return () => window.clearTimeout(timer)
  }, [added])

  const colorInStock = variants.some((variant) => variant.color === color && variant.inStock)
  const selected = variants.find((variant) => variant.color === color && variant.size === size)
  const calcVariant = selected ?? variants.find((variant) => variant.inStock)
  const unavailable = !product.inStock || !colorInStock
  const price = selected?.priceMinor ?? product.priceMinor

  const onColor = (next: string) => {
    setColor(next)
    const sizeInStock = variants.some(
      (variant) => variant.color === next && variant.size === size && variant.inStock,
    )
    if (!sizeInStock) setSize('')
    setSizeError(false)
  }

  const onSize = (next: string) => {
    setSize(next)
    setSizeError(false)
    setAdded(false)
  }

  const onBuy = () => {
    if (!selected) {
      if (needsSize) {
        setSizeError(true)
        sizesRef.current?.scrollIntoView({ block: 'center', behavior: 'smooth' })
      }
      return
    }
    add({
      variantId: selected.id,
      productSlug: product.slug,
      name: product.name,
      image: product.image,
      size: selected.size,
      color: selected.color,
      priceMinor: selected.priceMinor,
    })
    setAdded(true)
  }

  const buyLabel = unavailable ? 'Нет в наличии' : added ? 'Добавлено' : 'Добавить в корзину'

  return (
    <div className="mx-auto max-w-[1280px] px-4 pb-[220px] lg:grid lg:grid-cols-[minmax(0,1.1fr)_minmax(0,1fr)] lg:gap-12 lg:px-8 lg:pt-8 lg:pb-16">
      <div>
        <nav
          aria-label="Хлебные крошки"
          className="py-4 font-mono text-xs uppercase tracking-[0.12em] text-muted"
        >
          <ol className="flex flex-wrap gap-x-2">
            <li>
              <Link to="/" className="hover:text-ink">
                Главная
              </Link>
              <span aria-hidden="true"> / </span>
            </li>
            {product.categorySlug && (
              <li>
                <Link to={`/catalog/${product.categorySlug}`} className="hover:text-ink">
                  {product.categoryName}
                </Link>
                <span aria-hidden="true"> / </span>
              </li>
            )}
            <li aria-current="page" className="text-ink">
              {product.name}
            </li>
          </ol>
        </nav>
        <img
          src={product.images[photo] ?? product.image}
          alt={product.name}
          style={{ objectPosition: photo === 0 ? product.imagePosition : 'center' }}
          className="aspect-[3/4] max-h-[calc(100vh-160px)] w-full rounded-3xl object-cover lg:rounded-[32px]"
        />
        {product.images.length > 1 && (
          <div className="mt-3 flex gap-2 overflow-x-auto">
            {product.images.map((src, index) => (
              <button
                key={src}
                type="button"
                aria-label={`Фото ${index + 1}`}
                aria-pressed={index === photo}
                onClick={() => setPhoto(index)}
                className={`h-20 w-16 shrink-0 overflow-hidden rounded-xl border-2 ${index === photo ? 'border-ink' : 'border-transparent'}`}
              >
                <img src={src} alt="" className="h-full w-full object-cover" />
              </button>
            ))}
          </div>
        )}
      </div>

      <div className="lg:sticky lg:top-32 lg:self-start">
        <p className="mt-6 font-mono text-xs uppercase tracking-[0.12em] text-muted lg:mt-0">
          MOVLAEV
        </p>
        <h1 className="mt-2 font-display text-3xl font-semibold tracking-[-0.04em]">
          {product.name}
        </h1>
        <p className="mt-3 hidden text-2xl font-semibold lg:block">{formatPrice(price)}</p>

        <div ref={sizesRef} className="mt-8">
          <VariantPicker
            variants={variants}
            color={color}
            size={size}
            onColor={onColor}
            onSize={onSize}
          />
        </div>

        {/* The calculator asks about the chosen variant, or the first one in stock, for one piece. */}
        <InstallmentCalculator
          items={calcVariant ? [{ variant_id: calcVariant.id, quantity: 1 }] : []}
          enabled={installment && calcVariant !== undefined}
        />

        <div className="fixed inset-x-0 bottom-[calc(64px+env(safe-area-inset-bottom))] z-30 flex items-center justify-between gap-3 border-line border-t bg-paper/95 px-4 py-3 backdrop-blur-md lg:static lg:mt-8 lg:flex-col lg:items-stretch lg:border-0 lg:bg-transparent lg:p-0 lg:backdrop-blur-none">
          <div className="flex flex-col lg:hidden">
            <span className="text-lg font-semibold">{formatPrice(price)}</span>
          </div>
          <div className="flex flex-1 flex-col gap-2 lg:flex-none">
            <div className="flex items-center gap-3">
              <button
                type="button"
                onClick={onBuy}
                disabled={unavailable}
                className="h-12 flex-1 rounded-full bg-ink px-6 text-base font-medium text-white disabled:bg-line disabled:text-muted"
              >
                {buyLabel}
              </button>
              {added && (
                <Link to="/cart" className="shrink-0 text-sm underline underline-offset-4">
                  В корзину
                </Link>
              )}
            </div>
            {sizeError && (
              <p role="alert" className="text-sm text-accent">
                Выберите размер
              </p>
            )}
          </div>
        </div>

        <section className="mt-10 border-line border-t pt-6">
          <h2 className="font-display text-lg font-semibold tracking-[-0.02em]">О товаре</h2>
          <p className="mt-3 whitespace-pre-line text-sm leading-6 text-muted">
            {product.description}
          </p>
          {product.samplePhoto && (
            <p className="mt-4 font-mono text-xs uppercase tracking-[0.12em] text-muted">
              Фото для примера: цвет и детали уточните у продавца
            </p>
          )}
          <p className="mt-3 text-sm leading-6">
            Как заказать: добавьте вещи в корзину и отправьте список в WhatsApp или Telegram.
          </p>
        </section>
      </div>

      {related.length > 0 && (
        <section className="mt-12 lg:col-span-2">
          <h2 className="font-display text-xl font-semibold tracking-[-0.03em]">Похожие товары</h2>
          <ul className="mt-5 grid grid-cols-2 gap-4 lg:grid-cols-4">
            {related.map((item) => (
              <li key={item.id}>
                <Link to={`/product/${item.slug}`} className="block">
                  <img
                    src={item.image}
                    alt={item.name}
                    style={{ objectPosition: item.imagePosition }}
                    className="aspect-[3/4] w-full rounded-2xl object-cover"
                  />
                  <span className="mt-2 block text-sm">{item.name}</span>
                  <span className="block text-sm font-semibold">
                    {formatPrice(item.priceMinor)}
                  </span>
                </Link>
              </li>
            ))}
          </ul>
        </section>
      )}
    </div>
  )
}

export default function Product({ loaderData }: Route.ComponentProps) {
  const { product, related, installment } = loaderData
  return (
    <ProductView key={product.id} product={product} related={related} installment={installment} />
  )
}
