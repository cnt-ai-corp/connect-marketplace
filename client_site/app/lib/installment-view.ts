// Turns the marketplace answers into the props the installment components take. Money stays in minor units (копейки).
export type Program = 'bnpl' | 'murabaha'

export interface Payment {
  n: number
  dueDate: string
  amount: number
}

export interface ProgramExample {
  planTitle: string
  downPayment: number
  markup: number
  totalAmount: number
  schedule: Payment[]
}

export interface ProgramView {
  program: Program
  title: string
  subtitle: string
  example: ProgramExample
}

export interface ResultSummary {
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

type Json = Record<string, unknown>

const PROGRAMS: readonly Program[] = ['bnpl', 'murabaha']

function object(value: unknown): Json | null {
  return typeof value === 'object' && value !== null && !Array.isArray(value)
    ? (value as Json)
    : null
}

function text(value: unknown): string | null {
  return typeof value === 'string' ? value : null
}

function money(value: unknown): number | null {
  return typeof value === 'number' && Number.isInteger(value) && value >= 0 ? value : null
}

function program(value: unknown): Program | null {
  return PROGRAMS.find((code) => code === value) ?? null
}

function payment(value: unknown): Payment | null {
  const item = object(value)
  if (!item) return null
  const n = typeof item.n === 'number' ? item.n : null
  const dueDate = text(item.due_date)
  const amount = money(item.amount)
  if (n === null || dueDate === null || amount === null) return null
  return { n, dueDate, amount }
}

function schedule(value: unknown): Payment[] | null {
  if (!Array.isArray(value)) return null
  const payments = value.map(payment)
  return payments.every((item): item is Payment => item !== null) ? payments : null
}

// The buyer sees the price before the markup, the markup and the total. The total includes the markup.
export function priceLines(totalAmount: number, markup: number): { price: number; total: number } {
  return { price: totalAmount - markup, total: totalAmount }
}

// Only an https address may be shown as a button; anything else is dropped.
export function httpsUrl(value: unknown): string | null {
  if (typeof value !== 'string') return null
  try {
    return new URL(value).protocol === 'https:' ? value : null
  } catch {
    return null
  }
}

export function toProgram(value: unknown): ProgramView | null {
  const item = object(value)
  const example = object(item?.example)
  if (!item || !example) return null
  const code = program(item.program)
  const title = text(item.title)
  const subtitle = text(item.subtitle)
  const planTitle = text(example.plan_title)
  const downPayment = money(example.down_payment)
  const markup = money(example.markup)
  const totalAmount = money(example.total_amount)
  const payments = schedule(example.schedule)
  if (
    code === null ||
    title === null ||
    subtitle === null ||
    planTitle === null ||
    downPayment === null ||
    markup === null ||
    totalAmount === null ||
    payments === null
  ) {
    return null
  }
  return {
    program: code,
    title,
    subtitle,
    example: { planTitle, downPayment, markup, totalAmount, schedule: payments },
  }
}

// An answer without a list (an older marketplace) means no programs.
export function toPrograms(value: unknown): ProgramView[] {
  if (!Array.isArray(value)) return []
  return value.map(toProgram).filter((item): item is ProgramView => item !== null)
}

// null when the marketplace sends no summary (an older answer or a purchase not yet arranged).
export function toSummary(value: unknown): ResultSummary | null {
  const item = object(value)
  if (!item) return null
  const code = program(item.program)
  const partnerTitle = text(item.partner_title)
  const planTitle = text(item.plan_title)
  const downPayment = money(item.down_payment)
  const markup = money(item.markup)
  const regularPayment = money(item.regular_payment)
  const lastDueDate = text(item.last_due_date)
  const totalAmount = money(item.total_amount)
  const payments = schedule(item.schedule)
  if (
    code === null ||
    partnerTitle === null ||
    planTitle === null ||
    downPayment === null ||
    markup === null ||
    regularPayment === null ||
    lastDueDate === null ||
    totalAmount === null ||
    payments === null
  ) {
    return null
  }
  return {
    partnerTitle,
    program: code,
    planTitle,
    downPayment,
    markup,
    regularPayment,
    lastDueDate,
    totalAmount,
    schedule: payments,
  }
}
