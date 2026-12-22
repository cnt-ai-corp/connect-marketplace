import { formatKopecks, plural } from '~/lib/format'
import type { Fetcher } from '~/lib/installment-request'
import type { Program } from '~/lib/installment-view'

export interface CalculatorLine {
  variant_id: string
  quantity: number
}

export type Interval = 'week' | 'two_weeks' | 'month'

export interface CalculatorOption {
  program: Program
  title: string
  down_payment: number
  installments: number
  interval: Interval | null
  regular_payment: number
  markup: number
  total_amount: number
}

export interface Calculated {
  validUntil: string | null
  options: CalculatorOption[]
}

const PROGRAMS: readonly Program[] = ['bnpl', 'murabaha']
const INTERVALS: readonly Interval[] = ['week', 'two_weeks', 'month']
const JSON_HEADERS = { 'content-type': 'application/json' }

function whole(value: unknown, min: number): value is number {
  return typeof value === 'number' && Number.isInteger(value) && value >= min
}

function option(value: unknown): CalculatorOption | null {
  if (typeof value !== 'object' || value === null) return null
  const v = value as Record<string, unknown>
  const program = PROGRAMS.find((known) => known === v.program)
  const interval =
    v.interval === null ? null : (INTERVALS.find((known) => known === v.interval) ?? undefined)
  if (!program || interval === undefined) return null
  if (typeof v.title !== 'string' || v.title.trim() === '') return null
  if (!whole(v.down_payment, 0) || !whole(v.installments, 1)) return null
  if (!whole(v.regular_payment, 0) || !whole(v.markup, 0) || !whole(v.total_amount, 0)) return null
  return {
    program,
    title: v.title,
    down_payment: v.down_payment,
    installments: v.installments,
    interval,
    regular_payment: v.regular_payment,
    markup: v.markup,
    total_amount: v.total_amount,
  }
}

// Keeps each option that passes every check; a wrong one is skipped, and a repeated programme keeps its first answer.
export function toCalculator(value: unknown): CalculatorOption[] {
  if (!Array.isArray(value)) return []
  const seen = new Set<Program>()
  const options: CalculatorOption[] = []
  for (const item of value) {
    const parsed = option(item)
    if (!parsed || seen.has(parsed.program)) continue
    seen.add(parsed.program)
    options.push(parsed)
  }
  return options
}

// null means the calculator cannot be read now, or it has no options: the page shows nothing then.
export async function loadCalculator(
  items: CalculatorLine[],
  signal: AbortSignal,
  fetcher: Fetcher = fetch,
): Promise<Calculated | null> {
  try {
    const response = await fetcher('/installment/calculator', {
      method: 'POST',
      headers: JSON_HEADERS,
      body: JSON.stringify({ items }),
      signal,
    })
    if (!response.ok) return null
    const data = (await response.json()) as { valid_until?: unknown; options?: unknown } | null
    const options = toCalculator(data?.options)
    if (options.length === 0) return null
    return {
      validUntil: typeof data?.valid_until === 'string' ? data.valid_until : null,
      options,
    }
  } catch {
    return null
  }
}

const INTERVAL_TEXT: Record<Interval, string> = {
  week: ' каждую неделю',
  two_weeks: ' каждые 2 недели',
  month: ' каждый месяц',
}

// The main line of one option: the down payment, then the payments and their interval.
export function optionText(item: CalculatorOption): string {
  const payments = `${item.installments} ${plural(item.installments, 'платёж', 'платежа', 'платежей')}`
  const regular = `по ${formatKopecks(item.regular_payment)}${item.interval ? INTERVAL_TEXT[item.interval] : ''}`
  if (item.down_payment > 0) {
    return `В рассрочку: первый взнос ${formatKopecks(item.down_payment)}, затем ${payments} ${regular}`
  }
  return `В рассрочку: ${payments} ${regular}`
}
