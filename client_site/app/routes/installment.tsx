import { InstallmentOption } from '@cnt-ai/connect-installments'
import { type FormEvent, useEffect, useRef, useState, useSyncExternalStore } from 'react'
import type { MetaDescriptor } from 'react-router'
import { Link } from 'react-router'
import { InstallmentSkeleton } from '~/components/installment-skeleton'
import { useCart } from '~/lib/cart'
import { isDesktop } from '~/lib/desktop'
import { formatPrice } from '~/lib/format'
import { type ContactErrors, checkContact } from '~/lib/installment-form'
import { currentAttempt, isCurrentAttempt, settleAttempt } from '~/lib/installment-key'
import { loadPrograms, startUntilKnown } from '~/lib/installment-request'
import type { Program, ProgramView } from '~/lib/installment-view'
import { useLoadingStage } from '~/lib/loading-stage'
import { composition } from '~/lib/order-reference'
import { pageMeta } from '~/lib/seo'
import type { loader as rootLoader } from '~/root'
import type { Route } from './+types/installment'

type RootData = Awaited<ReturnType<typeof rootLoader>>

const noopSubscribe = () => () => {}
const RESULT_PATH = '/installment/result'

const START_FAILED = 'Не удалось оформить рассрочку. Попробуйте позже или напишите продавцу.'
const START_MESSAGES: Record<number, string> = {
  400: 'Проверьте заполненные поля.',
  403: START_FAILED,
  422: 'Не удалось оформить рассрочку: проверьте корзину и наличие товаров. Можно также написать продавцу.',
}

type Phase = 'idle' | 'sending' | 'checking' | 'stuck'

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
  const [phase, setPhase] = useState<Phase>('idle')
  const [notice, setNotice] = useState<string | null>(null)
  const [loadFailed, setLoadFailed] = useState(false)
  const [attempt, setAttempt] = useState(0)
  // The address of the installment page, known only after the server answers. Kept until the page leaves.
  const [openUrl, setOpenUrl] = useState<string | null>(null)
  const [sends, setSends] = useState(0)
  const listStage = useLoadingStage(programs === null && !loadFailed, attempt)
  const sendStage = useLoadingStage(phase === 'sending' && openUrl === null, sends)
  const linkStage = useLoadingStage(openUrl !== null, openUrl)
  // The body and its key are made once per submit: every repeat sends them unchanged.
  const pendingBody = useRef<string | null>(null)
  const pendingKey = useRef<string | null>(null)
  const controller = useRef<AbortController | null>(null)
  const lines = cart.lines

  function retryLoad() {
    setLoadFailed(false)
    setAttempt((count) => count + 1)
  }

  // The programmes depend on the cart: every change asks the marketplace again.
  // biome-ignore lint/correctness/useExhaustiveDependencies: a retry changes `attempt` so the programmes load again
  useEffect(() => {
    if (lines.length === 0) return
    let cancelled = false
    setPrograms(null)
    setLoadFailed(false)
    loadPrograms(
      lines.map((line) => ({ variant_id: line.variantId, quantity: line.quantity })),
    ).then((list) => {
      if (cancelled) return
      if (list === null) {
        setLoadFailed(true)
        return
      }
      setPrograms(list)
      setProgram((previous) =>
        list.some((item) => item.program === previous) ? previous : (list[0]?.program ?? null),
      )
    })
    return () => {
      cancelled = true
    }
  }, [lines, attempt])

  // Leaving the page stops any running check. A page restored from the back-forward cache starts idle again.
  useEffect(() => {
    const onShow = (event: PageTransitionEvent) => {
      if (!event.persisted) return
      controller.current?.abort()
      pendingBody.current = null
      pendingKey.current = null
      setOpenUrl(null)
      setPhase('idle')
    }
    window.addEventListener('pageshow', onShow)
    return () => {
      window.removeEventListener('pageshow', onShow)
      controller.current?.abort()
    }
  }, [])

  // Same frame as the ready page, so the server render and the first browser render match.
  if (!mounted) {
    return (
      <section className="mx-auto max-w-[1280px] px-4 pt-6 pb-28 md:pt-12 lg:px-8">
        <h1 className="font-display text-3xl font-semibold tracking-[-0.04em]">Оформление</h1>
        <div aria-hidden="true" className="mt-6 min-h-96 rounded-3xl bg-card md:rounded-[32px]" />
      </section>
    )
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

  if (loadFailed) {
    return (
      <section className="mx-auto max-w-3xl px-4 pt-16 pb-24 text-center">
        <h1 className="font-display text-3xl font-semibold tracking-[-0.04em]">Рассрочка</h1>
        <p className="mt-4 text-muted">Не удалось загрузить условия рассрочки.</p>
        <div className="mt-6 flex flex-col items-center gap-3">
          <button
            type="button"
            onClick={retryLoad}
            className="min-h-11 rounded-full bg-ink px-6 py-3 text-white"
          >
            Повторить
          </button>
          <Link to="/cart" className="inline-block rounded-full bg-ink px-6 py-3 text-white">
            В корзину
          </Link>
        </div>
      </section>
    )
  }

  if (programs === null) {
    return <InstallmentSkeleton stage={listStage} onRetry={retryLoad} />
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

  // Sends the saved body. An unknown answer is retried with the same body; a refusal or a redirect ends the wait.
  // A key that another tab has replaced is not sent again.
  async function run() {
    const body = pendingBody.current
    const key = pendingKey.current
    if (body === null || key === null) return
    controller.current?.abort()
    const current = new AbortController()
    controller.current = current
    setPhase('sending')
    const outcome = await startUntilKnown(body, {
      onUnknown: () => setPhase('checking'),
      signal: current.signal,
      isCurrent: () => isCurrentAttempt(key),
    })
    if (current.signal.aborted) return
    if (outcome.kind === 'redirect') {
      settleAttempt(key)
      // A computer shows the QR code on the result page; a phone goes to the payment page itself.
      const target = outcome.qr && isDesktop() ? RESULT_PATH : outcome.url
      setOpenUrl(target)
      window.location.assign(target)
      return
    }
    if (outcome.kind === 'superseded') {
      pendingBody.current = null
      pendingKey.current = null
      setPhase('idle')
      return
    }
    if (outcome.kind === 'refused') {
      pendingBody.current = null
      pendingKey.current = null
      setNotice(START_MESSAGES[outcome.status] ?? START_FAILED)
      setPhase('idle')
      return
    }
    setPhase('stuck')
  }

  function submit(event: FormEvent<HTMLFormElement>) {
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
    // A new programme or a changed cart is a new purchase: its key comes with the keys it replaces.
    const { key, replaces } = currentAttempt(`${composition(lines)}|${program}`)
    pendingKey.current = key
    setSends((count) => count + 1)
    pendingBody.current = JSON.stringify({
      key,
      replaces,
      items: lines.map((line) => ({ variant_id: line.variantId, quantity: line.quantity })),
      contact: checked.contact,
      program,
      consent: true,
    })
    void run()
  }

  return (
    <section className="mx-auto max-w-[1280px] px-4 pt-6 pb-28 md:pt-12 lg:px-8">
      <h1 className="font-display text-3xl font-semibold tracking-[-0.04em]">Оформление</h1>

      <div className="mt-6 md:grid md:grid-cols-[1fr_400px] md:items-start md:gap-8">
        <div className="flex flex-col gap-6">
          <fieldset disabled={phase !== 'idle'} className="flex flex-col gap-3">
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
              <fieldset disabled={phase !== 'idle'} className="contents">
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
                      Согласен на обработку имени, телефона и адреса, чтобы оформить заказ.
                      Подробнее в{' '}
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
                  disabled={phase !== 'idle' || !program}
                  className="h-14 w-full rounded-full bg-ink font-medium text-white disabled:opacity-40"
                >
                  Продолжить с Connect
                </button>
              </fieldset>
              {openUrl !== null && (
                <>
                  <p role="status" className="text-sm text-muted">
                    Открываем страницу рассрочки…
                  </p>
                  {linkStage === 'slow' && (
                    <a
                      href={openUrl}
                      className="flex h-14 w-full items-center justify-center rounded-full bg-ink font-medium text-white"
                    >
                      Перейти к рассрочке
                    </a>
                  )}
                </>
              )}
              {openUrl === null && phase === 'sending' && (
                <p role="status" className="text-sm text-muted">
                  {sendStage === 'slow'
                    ? 'Соединение медленное. Продолжаем оформление.'
                    : 'Открываем страницу рассрочки…'}
                </p>
              )}
              {openUrl === null && phase === 'checking' && (
                <p role="status" className="text-sm text-muted">
                  Проверяем оформление. Не закрывайте страницу.
                </p>
              )}
              {phase === 'stuck' && (
                <>
                  <p role="alert" className="text-sm text-red-700">
                    Пока не удалось узнать, создано ли оформление. Проверьте ещё раз: второй договор
                    не появится.
                  </p>
                  <button
                    type="button"
                    onClick={() => void run()}
                    className="h-14 w-full rounded-full bg-ink font-medium text-white"
                  >
                    Проверить ещё раз
                  </button>
                </>
              )}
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
