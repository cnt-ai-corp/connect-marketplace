import { useEffect, useState } from 'react'
import type { MetaDescriptor } from 'react-router'
import { useLoaderData, useRouteLoaderData } from 'react-router'
import { ChatLinks } from '~/components/chat-links'
import { DeclinedNotice } from '~/components/installments/declined-notice'
import { ResultCard } from '~/components/installments/result-card'
import { useCart } from '~/lib/cart'
import { installmentStatus, readInstallmentToken, readPreviewCode } from '~/lib/installment.server'
import { isFinished, type ResultView, resultCopy } from '~/lib/installment-copy'
import { forgetAttempt } from '~/lib/installment-key'
import { pageMeta } from '~/lib/seo'
import type { SiteConfig } from '~/lib/types'
import type { loader as rootLoader } from '~/root'
import type { Route } from './+types/installment-result'

type RootData = Awaited<ReturnType<typeof rootLoader>>

const POLL_MS = 5_000
const POLL_LIMIT_MS = 120_000
const CLEARED_KEY = 'movlaev-installment-cleared'
const CHAT_MESSAGE = 'Здравствуйте! Хочу уточнить оформление рассрочки.'

// The purchase is found through the cookie only. A marketplace that cannot be reached shows «checking», not an error.
export async function loader({ request }: Route.LoaderArgs) {
  const token = readInstallmentToken(request)
  if (!token) return { view: null as ResultView }
  try {
    return { view: (await installmentStatus(token, readPreviewCode(request))) as ResultView }
  } catch {
    return { view: { status: 'checking', order_number: null } as ResultView }
  }
}

// Not indexed, not cached, and no address of this page leaves the browser in a Referer header.
export function headers() {
  return { 'Cache-Control': 'no-store', 'Referrer-Policy': 'no-referrer' }
}

export function meta({ matches }: Route.MetaArgs): MetaDescriptor[] {
  const root = matches.find((match) => match?.id === 'root')?.loaderData as RootData | undefined
  return pageMeta({
    title: 'Рассрочка | MOVLAEV',
    description: 'Статус оформления рассрочки.',
    url: `${root?.config.siteUrl ?? ''}/installment/result`,
    noindex: true,
  })
}

export default function InstallmentResult() {
  const initial = useLoaderData<typeof loader>().view
  const root = useRouteLoaderData<RootData>('root')
  const config: SiteConfig = root?.config ?? { siteUrl: '', ownerWhatsapp: '', ownerTelegram: '' }
  const { clear: clearCart } = useCart()
  const [view, setView] = useState<ResultView>(initial)
  const active = view !== null && !isFinished(view)

  // Polls the cookie-based status every 5 seconds, for at most two minutes from the page load.
  useEffect(() => {
    if (!active) return
    const until = Date.now() + POLL_LIMIT_MS
    let stopped = false
    let timer: ReturnType<typeof setTimeout> | undefined

    const tick = async () => {
      try {
        const response = await fetch('/installment/status', {
          cache: 'no-store',
          headers: { accept: 'application/json' },
        })
        if (response.status === 404) setView(null)
        else if (response.ok) setView((await response.json()) as ResultView)
      } catch {
        // A failed poll keeps the last known status.
      }
      if (!stopped && Date.now() + POLL_MS < until) timer = setTimeout(tick, POLL_MS)
    }

    timer = setTimeout(tick, POLL_MS)
    return () => {
      stopped = true
      clearTimeout(timer)
    }
  }, [active])

  // Clears the cart once per order number, even when this page is opened again.
  useEffect(() => {
    if (!view || !isFinished(view)) return
    forgetAttempt()
    if (view.status !== 'completed' || !view.order_number) return
    try {
      if (window.localStorage.getItem(CLEARED_KEY) === view.order_number) return
      window.localStorage.setItem(CLEARED_KEY, view.order_number)
    } catch {
      // Blocked storage: the cart is cleared anyway, once per visit.
    }
    clearCart()
  }, [view, clearCart])

  const copy = resultCopy(view)

  return (
    <section className="mx-auto max-w-2xl px-4 pt-16 pb-24">
      <ResultCard
        title={copy.title}
        text={copy.text}
        orderNumber={view?.status === 'completed' ? view.order_number : null}
      />
      {view?.status === 'declined' && <DeclinedNotice />}
      <div className="mx-auto mt-10 max-w-sm">
        <ChatLinks config={config} message={CHAT_MESSAGE} />
      </div>
    </section>
  )
}
