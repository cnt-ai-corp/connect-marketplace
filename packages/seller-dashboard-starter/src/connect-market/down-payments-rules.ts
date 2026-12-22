import type { DownPaymentRow } from './installments-client'

export type DownPaymentStatus = 'not_received' | 'claimed' | 'overdue' | 'waiting'

// Amounts arrive in kopecks. Dividing by 100 happens only here, for display.
export function formatKopecks(amount: number, currency: string, locale: string): string {
  return new Intl.NumberFormat(locale, {
    style: 'currency',
    currency,
    minimumFractionDigits: amount % 100 === 0 ? 0 : 2,
  }).format(amount / 100)
}

// The total arrives as a decimal string in rubles. Kopecks are shown only when they are not zero.
export function formatTotal(total: string, currency: string, locale: string): string {
  const value = Number(total)
  if (total.trim() === '' || !Number.isFinite(value)) return total
  return new Intl.NumberFormat(locale, {
    style: 'currency',
    currency,
    minimumFractionDigits: /\.\d*[1-9]/.test(total) ? 2 : 0,
  }).format(value)
}

// The order of the checks matters: the seller's answer wins over the customer's claim, and a claim wins over a passed deadline.
export function downPaymentStatus(
  row: Pick<DownPaymentRow, 'state' | 'claimed_at' | 'expires_at'>,
  now: number,
): DownPaymentStatus {
  if (row.state === 'not_received') return 'not_received'
  if (row.claimed_at) return 'claimed'
  if (row.expires_at && Date.parse(row.expires_at) <= now) return 'overdue'
  return 'waiting'
}

export function itemsText(items: DownPaymentRow['items']): string {
  return items
    .map((item) => (item.quantity === 1 ? item.name : `${item.name} × ${item.quantity}`))
    .join(', ')
}
