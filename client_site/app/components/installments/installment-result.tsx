import { formatDueDate } from '~/components/installments/installment-option'
import { formatPrice } from '~/lib/format'
import type { Payment, Program } from '~/lib/installment-view'

export interface InstallmentResultProps {
  merchantReference: string
  summary: {
    partnerTitle: string
    program: Program
    planTitle: string
    downPayment: number
    markup: number
    regularPayment: number
    lastDueDate: string
    totalAmount: number
    schedule: Payment[]
  }
  deliveryText?: string
  continueUrl: string
  scheduleUrl?: string
}

// The finished installment: what was agreed, with the schedule. Plain props only.
export function InstallmentResult({
  merchantReference,
  summary,
  deliveryText,
  continueUrl,
  scheduleUrl,
}: InstallmentResultProps) {
  return (
    <div className="rounded-3xl bg-card p-6 md:rounded-[32px]">
      <h1 className="font-display text-3xl font-semibold tracking-[-0.04em]">
        Заказ {merchantReference} оформлен в рассрочку
      </h1>
      <p className="mt-2 text-sm text-muted">Партнёр: {summary.partnerTitle}</p>

      <dl className="mt-6 grid grid-cols-2 gap-x-4 gap-y-3 text-sm">
        <dt className="text-muted">План</dt>
        <dd className="text-right">{summary.planTitle}</dd>
        <dt className="text-muted">Первый платёж</dt>
        <dd className="text-right">{formatPrice(summary.downPayment)}</dd>
        <dt className="text-muted">Наценка</dt>
        <dd className="text-right">{formatPrice(summary.markup)}</dd>
        <dt className="text-muted">Регулярный платёж</dt>
        <dd className="text-right">{formatPrice(summary.regularPayment)}</dd>
        <dt className="text-muted">Последний платёж</dt>
        <dd className="text-right">{formatDueDate(summary.lastDueDate)}</dd>
      </dl>

      <ol className="mt-6 flex flex-col gap-2 text-sm">
        {summary.schedule.map((payment) => (
          <li key={payment.n} className="flex justify-between gap-3">
            <span className="text-muted">
              {payment.n}. {formatDueDate(payment.dueDate)}
            </span>
            <span>{formatPrice(payment.amount)}</span>
          </li>
        ))}
      </ol>

      <p className="mt-6 flex justify-between text-lg font-semibold">
        <span>Итого</span>
        <span>{formatPrice(summary.totalAmount)}</span>
      </p>

      {deliveryText && <p className="mt-4 text-sm text-muted">{deliveryText}</p>}

      <div className="mt-6 flex flex-col gap-3">
        {continueUrl && (
          <a
            href={continueUrl}
            rel="noopener noreferrer"
            className="flex h-14 items-center justify-center rounded-full bg-ink font-medium text-white"
          >
            Продолжить
          </a>
        )}
        {scheduleUrl && (
          <a href={scheduleUrl} className="text-center text-sm underline">
            График платежей
          </a>
        )}
      </div>
    </div>
  )
}
