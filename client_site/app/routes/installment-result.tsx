import {
  InstallmentDeclined,
  InstallmentQrBlock,
  InstallmentResult,
} from '@cnt-ai/connect-installments'
import { type ReactNode, useEffect, useRef, useState } from 'react'
import type { MetaDescriptor } from 'react-router'
import { useLoaderData, useRouteLoaderData } from 'react-router'
import { ChatLinks } from '~/components/chat-links'
import { DownPaymentCard } from '~/components/installments/down-payment-card'
import { ResultCard } from '~/components/installments/result-card'
import { useCart } from '~/lib/cart'
import {
  type InstallmentState,
  installmentStatus,
  readInstallmentToken,
  readPreviewCode,
} from '~/lib/installment.server'
import {
  isFinished,
  type ResultView,
  resultCopy,
  waitsForDownPayment,
} from '~/lib/installment-copy'
import { forgetAttempt } from '~/lib/installment-key'
import { nextPollDelay, readStatus } from '~/lib/installment-poll'
import { httpsUrl, toSummary } from '~/lib/installment-view'
import { pageMeta } from '~/lib/seo'
import type { SiteConfig } from '~/lib/types'
import type { loader as rootLoader } from '~/root'
import type { Route } from './+types/installment-result'

type RootData = Awaited<ReturnType<typeof rootLoader>>

// After this long the page says the check is still running and offers a button; the button works at any time.
const SLOW_AFTER_MS = 120_000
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

// The code is drawn only while the buyer must sign on the phone. The block and the notice below both read this.
function qrAddress(view: ResultView): string | null {
  if (view === null || waitsForDownPayment(view)) return null
  const state = view as InstallmentState
  const signing =
    state.status === 'waiting' || (state.status === 'finishing' && state.awaiting_customer === true)
  return signing ? httpsUrl(state.qr_url) : null
}

interface Live {
  failed: boolean
  refresh: () => void
}

// Chooses the block for the state. Nothing here offers a payment button.
function outcome(view: ResultView, siteUrl: string, live: Live): ReactNode {
  if (view === null) return <ResultCard {...resultCopy(view)} />
  const copy = resultCopy(view)

  if (view.status === 'completed') {
    // A returned contract is shown before the schedule: the schedule no longer applies.
    if (view.returned === true) return <ResultCard {...copy} />
    const summary = toSummary(view.summary)
    if (summary && view.order_number) {
      return (
        <>
          <h1 className="sr-only">Рассрочка</h1>
          <InstallmentResult
            merchantReference={view.order_number}
            summary={summary}
            continueUrl={`${siteUrl}/catalog`}
          />
        </>
      )
    }
    return <ResultCard {...copy} orderNumber={view.order_number} />
  }

  const state = view as InstallmentState
  if (waitsForDownPayment(view) && state.down_payment) {
    const { amount, expires_at, claimed_at, state: paymentState } = state.down_payment
    return (
      <DownPaymentCard
        amount={amount}
        expiresAt={expires_at}
        claimedAt={claimed_at}
        state={paymentState}
        continueHref={httpsUrl(state.continue_url)}
      />
    )
  }
  const qrUrl = qrAddress(view)
  if (qrUrl) {
    return (
      <>
        <h1 className="sr-only">Рассрочка</h1>
        <InstallmentQrBlock
          state={state.status === 'waiting' ? 'waiting' : 'processing'}
          offline={live.failed}
          qrUrl={qrUrl}
          pageUrl={httpsUrl(state.continue_url) ?? undefined}
          onRefresh={live.refresh}
        />
      </>
    )
  }

  if (view.status === 'waiting') {
    const continueUrl = httpsUrl(view.continue_url)
    if (continueUrl) {
      return (
        <>
          <h1 className="sr-only">Рассрочка</h1>
          <InstallmentDeclined state="open" resumeUrl={continueUrl} />
        </>
      )
    }
    return <ResultCard {...copy} />
  }

  if (state.status === 'declined' && state.expired === true) {
    return (
      <>
        <ResultCard {...copy} />
        <div className="mt-6 text-center">
          <a
            href="/installment"
            className="inline-block min-h-11 rounded-full bg-ink px-6 py-3 text-white"
          >
            Создать заново
          </a>
        </div>
      </>
    )
  }

  if (state.status === 'finishing' && state.awaiting_customer === true) {
    const continueUrl = httpsUrl(state.continue_url)
    return (
      <>
        <ResultCard {...copy} />
        {continueUrl && (
          <div className="mt-6 text-center">
            <a
              href={continueUrl}
              className="inline-block min-h-11 rounded-full bg-ink px-6 py-3 text-white"
            >
              Продолжить
            </a>
          </div>
        )}
      </>
    )
  }

  if (view.status === 'declined') {
    return (
      <>
        <h1 className="sr-only">Рассрочка</h1>
        <InstallmentDeclined state="closed" />
        <div className="mt-6 text-center">
          <a href="/cart" className="inline-block rounded-full bg-ink px-6 py-3 text-white">
            Вернуться в корзину
          </a>
        </div>
      </>
    )
  }

  return <ResultCard {...copy} />
}

export default function InstallmentResultPage() {
  const initial = useLoaderData<typeof loader>().view
  const root = useRouteLoaderData<RootData>('root')
  const config: SiteConfig = root?.config ?? { siteUrl: '', ownerWhatsapp: '', ownerTelegram: '' }
  const { clear: clearCart } = useCart()
  const [view, setView] = useState<ResultView>(initial)
  const [failed, setFailed] = useState(false)
  const [slow, setSlow] = useState(false)
  const [lastCheckedAt, setLastCheckedAt] = useState<Date | null>(null)
  const openedAt = useRef(Date.now())
  // The schedule counts from the page opening, or from the moment the down payment wait starts or ends.
  const phase = useRef({ since: openedAt.current, waiting: false })
  const checkNow = useRef<() => void>(() => {})
  const active = view !== null && !isFinished(view)
  const waiting = waitsForDownPayment(view)
  const showQr = qrAddress(view) !== null

  // Checks the cookie-based status every 5 seconds for two minutes, then every 15 seconds for eight more, then stops.
  // While the down payment is awaited: every minute for an hour, then stops.
  // A check is also made when the tab becomes visible again and when the buyer presses the button.
  useEffect(() => {
    if (!active) return
    let stopped = false
    let inFlight = false
    let timer: ReturnType<typeof setTimeout> | undefined
    if (phase.current.waiting !== waiting) phase.current = { since: Date.now(), waiting }

    const schedule = () => {
      clearTimeout(timer)
      const delay = nextPollDelay(Date.now() - phase.current.since, waiting)
      if (delay !== null) timer = setTimeout(check, delay)
    }

    async function check() {
      if (inFlight || stopped) return
      clearTimeout(timer)
      inFlight = true
      const answer = await readStatus()
      inFlight = false
      if (stopped) return
      if (answer.kind === 'view') {
        setView(answer.view)
        setFailed(false)
        setLastCheckedAt(new Date())
      } else {
        setFailed(true)
      }
      schedule()
    }

    const onVisible = () => {
      if (document.visibilityState === 'visible') void check()
    }
    const slowTimer = setTimeout(
      () => setSlow(true),
      Math.max(0, SLOW_AFTER_MS - (Date.now() - openedAt.current)),
    )
    checkNow.current = () => void check()
    document.addEventListener('visibilitychange', onVisible)
    schedule()
    return () => {
      stopped = true
      clearTimeout(timer)
      clearTimeout(slowTimer)
      document.removeEventListener('visibilitychange', onVisible)
    }
  }, [active, waiting])

  // The cart is cleared only once the installment is completed, and once per order number.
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

  return (
    <section className="mx-auto max-w-2xl px-4 pt-16 pb-24">
      <div className="mx-auto max-w-[560px]">
        {outcome(view, config.siteUrl, { failed, refresh: () => checkNow.current() })}
        {/* With the code on screen, the block shows «Нет связи» itself, so only a slow check gets a notice. */}
        {active && (showQr ? !failed && slow : slow || failed) && (
          <div className="mt-6 text-center text-sm text-muted">
            {!showQr && !waiting && (
              <p>{failed ? 'Не удалось обновить статус.' : 'Оформление ещё проверяется.'}</p>
            )}
            {lastCheckedAt && (
              <p>
                Последняя проверка:{' '}
                {lastCheckedAt.toLocaleTimeString('ru-RU', { hour: '2-digit', minute: '2-digit' })}
              </p>
            )}
            <button
              type="button"
              onClick={() => checkNow.current()}
              className="mt-3 min-h-11 rounded-full bg-ink px-6 py-3 text-white"
            >
              Обновить статус
            </button>
          </div>
        )}
      </div>
      <div className="mx-auto mt-10 max-w-sm">
        <ChatLinks config={config} message={CHAT_MESSAGE} />
      </div>
    </section>
  )
}
