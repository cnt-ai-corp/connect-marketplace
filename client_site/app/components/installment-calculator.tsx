import { formatKopecks } from '~/lib/format'
import { type CalculatorLine, optionText } from '~/lib/installment-calculator'
import { useInstallmentCalculator } from '~/lib/use-installment-calculator'

// The installment options for these lines. Nothing is shown when there is no answer, so no error appears here.
export function InstallmentCalculator({
  items,
  enabled,
}: {
  items: CalculatorLine[]
  enabled: boolean
}) {
  const calculated = useInstallmentCalculator(items, enabled)
  if (!calculated) return null
  return (
    <section className="mt-6 rounded-3xl bg-card p-4 text-sm">
      <ul className="flex flex-col gap-3">
        {calculated.options.map((item) => (
          <li key={item.program}>
            <p>{optionText(item)}</p>
            {item.markup > 0 && (
              <p className="mt-1 text-muted">Полная сумма: {formatKopecks(item.total_amount)}</p>
            )}
          </li>
        ))}
      </ul>
      <p className="mt-3 text-muted">Точные условия увидите до подписания</p>
    </section>
  )
}
