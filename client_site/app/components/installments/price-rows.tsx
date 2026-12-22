import { formatPrice } from '~/lib/format'
import { priceLines } from '~/lib/installment-view'

// Price, markup and total in three rows. Spans only, so the rows can sit inside a label.
export function PriceRows({ totalAmount, markup }: { totalAmount: number; markup: number }) {
  const { price, total } = priceLines(totalAmount, markup)
  return (
    <span className="grid grid-cols-[1fr_auto] gap-x-4 gap-y-1 border-line border-t pt-3 text-sm">
      <span className="text-muted">Цена</span>
      <span className="text-right">{formatPrice(price)}</span>
      <span className="text-muted">Наценка</span>
      <span className="text-right">{markup === 0 ? 'Нет' : formatPrice(markup)}</span>
      <span className="font-medium">Итого</span>
      <span className="text-right font-medium">{formatPrice(total)}</span>
    </span>
  )
}
