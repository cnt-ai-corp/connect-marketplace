import { useSyncExternalStore } from 'react'
import type { MetaDescriptor } from 'react-router'
import { data, Link, useLoaderData, useRouteLoaderData } from 'react-router'
import { InstallmentCalculator } from '~/components/installment-calculator'
import { InstallmentLink } from '~/components/installment-link'
import { TelegramIcon, WhatsAppIcon } from '~/components/messenger-icons'
import { useCart } from '~/lib/cart'
import { formatPrice } from '~/lib/format'
import { installmentAvailable, readPreviewCode } from '~/lib/installment.server'
import { buildOrderMessage, telegramLink, telegramOrder, whatsappLink } from '~/lib/order-message'
import { rememberOrder, sendEntry } from '~/lib/order-outbox'
import { orderReference } from '~/lib/order-reference'
import { pageMeta } from '~/lib/seo'
import type { loader as rootLoader } from '~/root'
import type { Route } from './+types/cart'

type RootData = Awaited<ReturnType<typeof rootLoader>>

const noopSubscribe = () => () => {}

// A slow installment check must not hold the cart page: after this wait it counts as not available.
const INSTALLMENT_WAIT_MS = 1500

// A test buyer's page is never stored by a cache, so the shared cache cannot show it to others.
export async function loader({ request }: { request: Request }) {
  const preview = readPreviewCode(request)
  let timer: ReturnType<typeof setTimeout> | undefined
  const installment = await Promise.race([
    installmentAvailable(preview),
    new Promise<boolean>((resolve) => {
      timer = setTimeout(() => resolve(false), INSTALLMENT_WAIT_MS)
    }),
  ]).finally(() => clearTimeout(timer))
  if (!preview) return { installment }
  return data({ installment }, { headers: { 'Cache-Control': 'private, no-store' } })
}

// Route headers come from the loader's headers only when this export passes them on.
export function headers({ loaderHeaders }: { loaderHeaders: Headers }) {
  const cacheControl = loaderHeaders.get('Cache-Control')
  return cacheControl ? { 'Cache-Control': cacheControl } : {}
}

export function meta({ matches }: Route.MetaArgs): MetaDescriptor[] {
  const root = matches.find((match) => match?.id === 'root')?.loaderData as RootData | undefined
  return pageMeta({
    title: 'Корзина | MOVLAEV',
    description: 'Ваш заказ в MOVLAEV.',
    url: `${root?.config.siteUrl ?? ''}/cart`,
    noindex: true,
  })
}

function variantLabel(size: string, color: string): string {
  return [size ? `Размер ${size}` : '', color].filter(Boolean).join(' · ')
}

export default function Cart() {
  const { installment } = useLoaderData<typeof loader>()
  const root = useRouteLoaderData<RootData>('root')
  const config = root?.config ?? { siteUrl: '', ownerWhatsapp: '', ownerTelegram: '' }
  const cart = useCart()
  const mounted = useSyncExternalStore(
    noopSubscribe,
    () => true,
    () => false,
  )

  if (!mounted) {
    return <div aria-hidden="true" className="h-96 rounded-3xl bg-card md:rounded-[32px]" />
  }

  if (cart.lines.length === 0) {
    return (
      <section className="mx-auto max-w-3xl px-4 pt-16 pb-24 text-center">
        <h1 className="font-display text-3xl font-semibold tracking-[-0.04em]">Корзина</h1>
        <p className="mt-4 text-muted">В корзине пока пусто</p>
        <Link to="/catalog" className="mt-6 inline-block rounded-full bg-ink px-6 py-3 text-white">
          В каталог
        </Link>
      </section>
    )
  }

  const reference = orderReference(cart.lines)
  const message = buildOrderMessage(cart.lines, config.siteUrl, reference)
  const whatsapp = whatsappLink(message, config.ownerWhatsapp)
  const telegramMessage = telegramOrder(cart.lines, config.siteUrl, reference)
  const telegram = telegramLink(telegramMessage.text, config.ownerTelegram, config.siteUrl)

  function copyFullOrder() {
    navigator.clipboard?.writeText(message).catch(() => {})
  }

  // The chat opens from the link itself; this request only records the same order in the marketplace.
  function sendOrder(messenger: 'whatsapp' | 'telegram') {
    const entry = {
      reference,
      messenger,
      items: cart.lines.map((line) => ({ variant_id: line.variantId, quantity: line.quantity })),
      at: Date.now(),
    }
    rememberOrder(entry)
    void sendEntry(entry)
  }

  function onTelegramClick() {
    sendOrder('telegram')
    if (telegramMessage.needsPaste) copyFullOrder()
  }

  return (
    <section className="mx-auto max-w-[1280px] px-4 pt-6 pb-28 md:pt-12 lg:px-8">
      <div className="flex items-center justify-between gap-4">
        <h1 className="font-display text-3xl font-semibold tracking-[-0.04em]">Корзина</h1>
        <button type="button" onClick={cart.clear} className="min-h-11 px-3 text-muted underline">
          Очистить
        </button>
      </div>

      <div className="mt-6 md:grid md:grid-cols-[1fr_400px] md:items-start md:gap-8">
        <ul className="flex flex-col gap-4">
          {cart.lines.map((line) => (
            <li key={line.variantId} className="flex gap-4 rounded-3xl bg-card p-4">
              <img
                src={line.image}
                alt=""
                width={96}
                height={128}
                loading="lazy"
                className="h-32 w-24 shrink-0 rounded-2xl object-cover"
              />
              <div className="flex min-w-0 flex-1 flex-col gap-2">
                <div className="flex justify-between gap-3">
                  <Link to={`/product/${line.productSlug}`} className="font-medium">
                    {line.name}
                  </Link>
                  <button
                    type="button"
                    onClick={() => cart.remove(line.variantId)}
                    className="min-h-11 shrink-0 text-muted underline"
                  >
                    Удалить
                  </button>
                </div>
                <p className="text-sm text-muted">{variantLabel(line.size, line.color)}</p>
                <div className="mt-auto flex items-center justify-between gap-3">
                  <div className="flex items-center">
                    <button
                      type="button"
                      aria-label="Уменьшить количество"
                      disabled={line.quantity <= 1}
                      onClick={() => cart.setQuantity(line.variantId, line.quantity - 1)}
                      className="size-11 rounded-full border border-line disabled:opacity-40"
                    >
                      −
                    </button>
                    <span aria-live="polite" className="w-10 text-center">
                      {line.quantity}
                    </span>
                    <button
                      type="button"
                      aria-label="Увеличить количество"
                      onClick={() => cart.setQuantity(line.variantId, line.quantity + 1)}
                      className="size-11 rounded-full border border-line"
                    >
                      +
                    </button>
                  </div>
                  <span className="font-medium">
                    {formatPrice(line.priceMinor * line.quantity)}
                  </span>
                </div>
              </div>
            </li>
          ))}
        </ul>

        <aside className="mt-6 rounded-3xl bg-card p-6 md:sticky md:top-32 md:mt-0 md:w-[400px] md:rounded-[32px]">
          <h2 className="font-display text-xl font-semibold tracking-[-0.04em]">Ваш заказ</h2>
          <div className="mt-4 flex flex-col gap-2">
            <p className="text-muted">Товары ({cart.count})</p>
            <p className="flex justify-between text-lg font-semibold">
              <span>Итого</span>
              <span>{formatPrice(cart.totalMinor)}</span>
            </p>
          </div>

          {installment && (
            <InstallmentCalculator
              items={cart.lines.map((line) => ({
                variant_id: line.variantId,
                quantity: line.quantity,
              }))}
              enabled
            />
          )}

          <div className="mt-6 flex flex-col gap-3">
            <InstallmentLink available={installment} />
            <a
              href={whatsapp}
              target="_blank"
              rel="noopener noreferrer"
              onClick={() => sendOrder('whatsapp')}
              className="flex h-14 items-center justify-center gap-2 rounded-full bg-[#1f8f4e] font-medium text-white"
            >
              <WhatsAppIcon />
              Отправить в WhatsApp
            </a>
            <a
              href={telegram}
              target="_blank"
              rel="noopener noreferrer"
              onClick={onTelegramClick}
              className="flex h-14 items-center justify-center gap-2 rounded-full bg-[#1f7fb8] font-medium text-white"
            >
              <TelegramIcon />
              Отправить в Telegram
            </a>
          </div>
          {telegramMessage.needsPaste && (
            <p className="mt-3 text-sm text-muted">
              Список большой: он скопируется, вставьте его в чат Telegram.
            </p>
          )}
          <p className="mt-4 text-sm text-muted">
            Откроется чат с готовым списком. Продавец ответит и подтвердит наличие и цену.
          </p>
        </aside>
      </div>
    </section>
  )
}
