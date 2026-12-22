import { InstallmentOption } from '@cnt-ai/connect-installments'
import { type FormEvent, useEffect, useState, useSyncExternalStore } from 'react'
import type { MetaDescriptor } from 'react-router'
import { Link } from 'react-router'
import { useCart } from '~/lib/cart'
import { formatPrice } from '~/lib/format'
import { type ContactErrors, checkContact } from '~/lib/installment-form'
import { attemptKey } from '~/lib/installment-key'
import { type Program, type ProgramView, toPrograms } from '~/lib/installment-view'
import { composition } from '~/lib/order-reference'
import { pageMeta } from '~/lib/seo'
import type { loader as rootLoader } from '~/root'
import type { Route } from './+types/installment'

type RootData = Awaited<ReturnType<typeof rootLoader>>

const noopSubscribe = () => () => {}

const START_MESSAGES: Record<number, string> = {
  400: 'Проверьте заполненные поля.',
  422: 'Не удалось оформить рассрочку: проверьте корзину и наличие товаров. Можно также написать продавцу.',
  429: 'Слишком много попыток. Подождите минуту и попробуйте снова.',
  202: 'Оформление уже создаётся. Подождите несколько секунд и нажмите кнопку ещё раз.',
  503: 'Сервис рассрочки временно недоступен. Попробуйте позже или напишите продавцу.',
}
const START_FAILED = 'Не удалось оформить рассрочку. Попробуйте позже или напишите продавцу.'

export function meta({ matches }: Route.MetaArgs): MetaDescriptor[] {
  const root = matches.find((match) => match?.id === 'root')?.loaderData as RootData | undefined
  return pageMeta({
    title: 'Рассрочка | MOVLAEV',
    description: 'Оформление покупки в рассрочку.',
    url: `${root?.config.siteUrl ?? ''}/installment`,
    noindex: true,
  })
}

interface TextFieldProps {
  id: string
  label: string
  value: string
  error?: string
  autoComplete?: string
  multiline?: boolean
  onChange: (value: string) => void
}

function TextField({ id, label, value, error, autoComplete, multiline, onChange }: TextFieldProps) {
  const describedBy = error ? `${id}-error` : undefined
  const className =
    'mt-2 w-full rounded-2xl border border-line bg-white px-4 py-3 text-base outline-none focus:border-ink'
  return (
    <div>
      <label htmlFor={id} className="font-medium">
        {label}
      </label>
      {multiline ? (
        <textarea
          id={id}
          name={id}
          value={value}
          rows={3}
          aria-invalid={error ? true : undefined}
          aria-describedby={describedBy}
          onChange={(event) => onChange(event.target.value)}
          className={className}
        />
      ) : (
        <input
          id={id}
          name={id}
          value={value}
          autoComplete={autoComplete}
          aria-invalid={error ? true : undefined}
          aria-describedby={describedBy}
          onChange={(event) => onChange(event.target.value)}
          className={className}
        />
      )}
      {error && (
        <p id={`${id}-error`} className="mt-1 text-sm text-red-700">
          {error}
        </p>
      )}
    </div>
  )
}

export default function Installment() {
  const cart = useCart()
  const mounted = useSyncExternalStore(
    noopSubscribe,
    () => true,
    () => false,
  )
  const [programs, setPrograms] = useState<ProgramView[] | null>(null)
  const [program, setProgram] = useState<Program | null>(null)
  const [name, setName] = useState('')
  const [phone, setPhone] = useState('')
  const [address, setAddress] = useState('')
  const [comment, setComment] = useState('')
  const [consent, setConsent] = useState(false)
  const [errors, setErrors] = useState<ContactErrors>({})
  const [busy, setBusy] = useState(false)
  const [notice, setNotice] = useState<string | null>(null)
  const lines = cart.lines

  // The programmes depend on the cart: every change asks the marketplace again.
  useEffect(() => {
    if (lines.length === 0) return
    let cancelled = false
    setPrograms(null)
    fetch('/installment/programs', {
      method: 'POST',
      headers: { 'content-type': 'application/json' },
      body: JSON.stringify({
        items: lines.map((line) => ({ variant_id: line.variantId, quantity: line.quantity })),
      }),
    })
      .then((response) => (response.ok ? response.json() : { programs: [] }))
      .then((data: unknown) => {
        if (cancelled) return
        const list = toPrograms((data as { programs?: unknown } | null)?.programs)
        setPrograms(list)
        setProgram((previous) =>
          list.some((item) => item.program === previous) ? previous : (list[0]?.program ?? null),
        )
      })
      .catch(() => {
        if (!cancelled) setPrograms([])
      })
    return () => {
      cancelled = true
    }
  }, [lines])

  if (!mounted) {
    return <div aria-hidden="true" className="h-96 rounded-3xl bg-card md:rounded-[32px]" />
  }

  if (lines.length === 0) {
    return (
      <section className="mx-auto max-w-3xl px-4 pt-16 pb-24 text-center">
        <h1 className="font-display text-3xl font-semibold tracking-[-0.04em]">Рассрочка</h1>
        <p className="mt-4 text-muted">В корзине пока пусто</p>
        <Link to="/catalog" className="mt-6 inline-block rounded-full bg-ink px-6 py-3 text-white">
          В каталог
        </Link>
      </section>
    )
  }

  if (programs === null) {
    return <div aria-hidden="true" className="h-96 rounded-3xl bg-card md:rounded-[32px]" />
  }

  if (programs.length === 0) {
    return (
      <section className="mx-auto max-w-3xl px-4 pt-16 pb-24 text-center">
        <h1 className="font-display text-3xl font-semibold tracking-[-0.04em]">Рассрочка</h1>
        <p className="mt-4 text-muted">Рассрочка сейчас недоступна.</p>
        <Link to="/cart" className="mt-6 inline-block rounded-full bg-ink px-6 py-3 text-white">
          В корзину
        </Link>
      </section>
    )
  }

  async function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault()
    const checked = checkContact({ name, phone, address, comment, consent })
    if (!checked.ok) {
      setErrors(checked.errors)
      setNotice(null)
      return
    }
    if (!program) return
    setErrors({})
    setNotice(null)
    setBusy(true)
    try {
      const response = await fetch('/installment/start', {
        method: 'POST',
        headers: { 'content-type': 'application/json' },
        body: JSON.stringify({
          // A new programme is a new purchase, so it gets a new key.
          key: attemptKey(`${composition(lines)}|${program}`),
          items: lines.map((line) => ({ variant_id: line.variantId, quantity: line.quantity })),
          contact: checked.contact,
          program,
          consent: true,
        }),
      })
      if (response.ok) {
        const data = (await response.json()) as { redirectUrl: string }
        window.location.assign(data.redirectUrl)
        return
      }
      setNotice(START_MESSAGES[response.status] ?? START_FAILED)
    } catch {
      setNotice(START_FAILED)
    }
    setBusy(false)
  }

  return (
    <section className="mx-auto max-w-[1280px] px-4 pt-6 pb-28 md:pt-12 lg:px-8">
      <h1 className="font-display text-3xl font-semibold tracking-[-0.04em]">Оформление</h1>

      <div className="mt-6 md:grid md:grid-cols-[1fr_400px] md:items-start md:gap-8">
        <div className="flex flex-col gap-6">
          <fieldset className="flex flex-col gap-3">
            <legend className="mb-3 font-display text-xl font-semibold tracking-[-0.04em]">
              Рассрочка
            </legend>
            {programs.map((item) => (
              <InstallmentOption
                key={item.program}
                program={item.program}
                title={item.title}
                subtitle={item.subtitle}
                example={item.example}
                name="program"
                value={item.program}
                checked={program === item.program}
                onSelect={(value) => setProgram(value as Program)}
              />
            ))}
            <p className="text-xs text-muted">Пример, срок вы выберете на следующем шаге</p>
          </fieldset>

          <div className="rounded-3xl bg-card p-6 md:rounded-[32px]">
            <h2 className="font-display text-xl font-semibold tracking-[-0.04em]">Ваши данные</h2>
            <form noValidate onSubmit={submit} className="mt-6 flex flex-col gap-5">
              <TextField
                id="name"
                label="Имя"
                value={name}
                error={errors.name}
                autoComplete="name"
                onChange={setName}
              />
              <TextField
                id="phone"
                label="Телефон"
                value={phone}
                error={errors.phone}
                autoComplete="tel"
                onChange={setPhone}
              />
              <TextField
                id="address"
                label="Город и адрес"
                value={address}
                error={errors.address}
                autoComplete="street-address"
                onChange={setAddress}
              />
              <TextField
                id="comment"
                label="Комментарий"
                value={comment}
                error={errors.comment}
                multiline
                onChange={setComment}
              />

              <div>
                <label className="flex gap-3 text-sm">
                  <input
                    type="checkbox"
                    name="consent"
                    checked={consent}
                    aria-invalid={errors.consent ? true : undefined}
                    aria-describedby={errors.consent ? 'consent-error' : undefined}
                    onChange={(event) => setConsent(event.target.checked)}
                    className="mt-1 size-5 shrink-0"
                  />
                  <span>
                    Согласен на обработку имени, телефона и адреса, чтобы оформить заказ. Подробнее
                    в{' '}
                    <Link to="/privacy" className="underline">
                      политике конфиденциальности
                    </Link>
                    .
                  </span>
                </label>
                {errors.consent && (
                  <p id="consent-error" className="mt-1 text-sm text-red-700">
                    {errors.consent}
                  </p>
                )}
              </div>

              <p className="text-sm text-muted">
                Доставка не входит в сумму, её условия согласует продавец.
              </p>
              <button
                type="submit"
                disabled={busy || !program}
                className="h-14 w-full rounded-full bg-ink font-medium text-white disabled:opacity-40"
              >
                Продолжить с Connect
              </button>
              {notice && (
                <p role="alert" className="text-sm text-red-700">
                  {notice}
                </p>
              )}
            </form>
          </div>
        </div>

        <aside className="mt-6 rounded-3xl bg-card p-6 md:sticky md:top-32 md:mt-0 md:w-[400px] md:rounded-[32px]">
          <h2 className="font-display text-xl font-semibold tracking-[-0.04em]">Ваш заказ</h2>
          <ul className="mt-4 flex flex-col gap-2 text-sm">
            {lines.map((line) => (
              <li key={line.variantId} className="flex justify-between gap-3">
                <span>
                  {line.name} × {line.quantity}
                </span>
                <span>{formatPrice(line.priceMinor * line.quantity)}</span>
              </li>
            ))}
          </ul>
          <p className="mt-4 flex justify-between text-lg font-semibold">
            <span>Итого</span>
            <span>{formatPrice(cart.totalMinor)}</span>
          </p>
        </aside>
      </div>
    </section>
  )
}
