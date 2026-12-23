import { useEffect, useState } from 'react'
import { formatKopecks } from '~/lib/format'

interface Props {
  amount: number
  expiresAt: string | null
  claimedAt: string | null
  state?: string
  continueHref: string | null
}

// The deadline and the time left depend on the browser clock, so they appear only after the page has loaded here.
// The clock is read again every minute and when the tab comes back, so the time left does not freeze.
export function DownPaymentCard({ amount, expiresAt, claimedAt, state, continueHref }: Props) {
  const [now, setNow] = useState<number | null>(null)
  useEffect(() => {
    const tick = () => setNow(Date.now())
    tick()
    const timer = setInterval(tick, 60_000)
    const onVisible = () => {
      if (document.visibilityState === 'visible') tick()
    }
    document.addEventListener('visibilitychange', onVisible)
    return () => {
      clearInterval(timer)
      document.removeEventListener('visibilitychange', onVisible)
    }
  }, [])

  const money = formatKopecks(amount)
  const notReceived = state === 'not_received'
  const expires = expiresAt ? Date.parse(expiresAt) : Number.NaN
  const passed = now !== null && Number.isFinite(expires) && expires <= now

  if (notReceived) {
    return (
      <Card
        title="Продавец не получил взнос"
        text={`Свяжитесь с продавцом. Взнос ${money} можно передать ещё раз или отказаться от покупки на странице договора.`}
        buttonLabel="Открыть договор"
        continueHref={continueHref}
      />
    )
  }

  // The buyer already said the money was handed over: no payment prompt, so nothing is paid twice.
  if (claimedAt) {
    return (
      <Card
        title="Договор подписан"
        text={`Первый взнос ${money}. Заказ оформится, когда продавец подтвердит получение.`}
        deadline="Вы отметили, что взнос передан. Ждём подтверждения продавца."
        buttonLabel="Открыть договор"
        continueHref={continueHref}
      />
    )
  }

  if (passed) {
    return (
      <Card
        title="Договор подписан"
        text={`Срок передачи взноса ${money} вышел. Не передавайте деньги, пока продавец не ответит.`}
        deadline="Ждём ответа продавца."
        buttonLabel="Открыть договор"
        continueHref={continueHref}
      />
    )
  }

  const deadline =
    now !== null && Number.isFinite(expires) && expires > now
      ? `Передать нужно до ${new Date(expires).toLocaleString('ru-RU', {
          day: 'numeric',
          month: 'long',
          hour: '2-digit',
          minute: '2-digit',
        })}. Осталось ${Math.floor((expires - now) / 3_600_000)} ч ${Math.floor(((expires - now) % 3_600_000) / 60_000)} мин.`
      : null

  return (
    <Card
      title="Договор подписан"
      text={`Передайте продавцу первый взнос ${money} и отметьте это на странице договора. Заказ оформится, когда продавец подтвердит получение.`}
      deadline={deadline}
      buttonLabel="Передать взнос"
      continueHref={continueHref}
    />
  )
}

function Card({
  title,
  text,
  deadline,
  buttonLabel,
  continueHref,
}: {
  title: string
  text: string
  deadline?: string | null
  buttonLabel: string
  continueHref: string | null
}) {
  return (
    <div className="rounded-3xl bg-card p-6 text-center md:rounded-[32px]">
      <h1 className="font-display text-3xl font-semibold tracking-[-0.04em]">{title}</h1>
      <p aria-live="polite" className="mt-4 text-muted">
        {text}
      </p>
      {deadline && <p className="mt-4 text-muted">{deadline}</p>}
      <p className="mt-4 text-muted">Страницу можно закрыть: оформление не потеряется.</p>
      {continueHref && (
        <div className="mt-6">
          <a
            href={continueHref}
            className="inline-block min-h-11 rounded-full bg-ink px-6 py-3 text-white"
          >
            {buttonLabel}
          </a>
        </div>
      )}
    </div>
  )
}
