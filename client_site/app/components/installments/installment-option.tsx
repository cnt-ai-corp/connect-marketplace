import { PriceRows } from '~/components/installments/price-rows'
import { formatPrice } from '~/lib/format'
import type { Payment, Program } from '~/lib/installment-view'

export interface InstallmentOptionProps {
  program: Program
  title: string
  subtitle: string
  example: {
    planTitle: string
    downPayment: number
    markup: number
    totalAmount: number
    schedule: Payment[]
  }
  name: string
  value: string
  checked: boolean
  disabled?: boolean
  onSelect?: (value: string) => void
}

const DAY = new Intl.DateTimeFormat('ru', { day: 'numeric', month: 'long', timeZone: 'UTC' })

// «5 января». A date that cannot be read is shown as it came.
export function formatDueDate(value: string): string {
  const date = new Date(`${value}T00:00:00Z`)
  return Number.isNaN(date.getTime()) ? value : DAY.format(date)
}

// One radio card per programme. The strip shows the payments; the amounts and dates come from the example.
export function InstallmentOption({
  title,
  subtitle,
  example,
  name,
  value,
  checked,
  disabled,
  onSelect,
}: InstallmentOptionProps) {
  const count = example.schedule.length
  return (
    <label
      className={`flex cursor-pointer flex-col gap-4 rounded-3xl border p-5 transition-colors ${
        checked ? 'border-ink' : 'border-line'
      } ${disabled ? 'cursor-not-allowed opacity-50' : ''} bg-card`}
    >
      <span className="flex items-start gap-3">
        <input
          type="radio"
          name={name}
          value={value}
          checked={checked}
          disabled={disabled}
          onChange={() => onSelect?.(value)}
          className="mt-1 size-5 shrink-0 accent-ink"
        />
        <span className="flex flex-col">
          <span className="font-medium">{title}</span>
          <span className="text-sm text-muted">{subtitle}</span>
        </span>
      </span>

      <span className="flex gap-1" aria-hidden="true">
        {example.schedule.map((payment, index) => (
          <span
            key={payment.n}
            className={`h-1.5 flex-1 rounded-full ${index === 0 ? 'bg-accent' : 'bg-line'}`}
            style={{ flexBasis: `${100 / count}%` }}
          />
        ))}
      </span>

      <span className="grid grid-cols-2 gap-x-3 gap-y-3 text-sm sm:grid-cols-4">
        {example.schedule.map((payment) => (
          <span key={payment.n} className="flex flex-col">
            <span className="font-medium">{formatPrice(payment.amount)}</span>
            <span className="text-muted">{formatDueDate(payment.dueDate)}</span>
          </span>
        ))}
      </span>

      <PriceRows totalAmount={example.totalAmount} markup={example.markup} />

      <span className="text-xs text-muted">Пример, срок вы выберете на следующем шаге</span>
    </label>
  )
}
