import { describe, expect, it, vi } from 'vitest'
import {
  type CalculatorOption,
  loadCalculator,
  optionText,
  toCalculator,
} from '~/lib/installment-calculator'
import type { Fetcher } from '~/lib/installment-request'

const NBSP = '\u00a0'

function option(overrides: Partial<CalculatorOption> = {}): CalculatorOption {
  return {
    program: 'bnpl',
    title: 'Рассрочка',
    down_payment: 0,
    installments: 3,
    interval: 'month',
    regular_payment: 1_000_000,
    markup: 0,
    total_amount: 3_000_000,
    ...overrides,
  }
}

describe('optionText', () => {
  it('names the down payment, then the payments and their interval', () => {
    expect(optionText(option({ down_payment: 2_500_000 }))).toBe(
      `В рассрочку: первый взнос 25${NBSP}000${NBSP}₽, затем 3 платежа по 10${NBSP}000${NBSP}₽ каждый месяц`,
    )
  })

  it('leaves the down payment out when it is zero', () => {
    expect(optionText(option())).toBe(`В рассрочку: 3 платежа по 10${NBSP}000${NBSP}₽ каждый месяц`)
  })

  it('uses the right plural form for 1, 3 and 5 payments', () => {
    expect(optionText(option({ installments: 1 }))).toContain('1 платёж ')
    expect(optionText(option({ installments: 3 }))).toContain('3 платежа ')
    expect(optionText(option({ installments: 5 }))).toContain('5 платежей ')
  })

  it('reads each interval', () => {
    expect(optionText(option({ interval: 'week' }))).toMatch(/по .+ каждую неделю$/)
    expect(optionText(option({ interval: 'two_weeks' }))).toMatch(/по .+ каждые 2 недели$/)
    expect(optionText(option({ interval: 'month' }))).toMatch(/по .+ каждый месяц$/)
    expect(optionText(option({ interval: null }))).toMatch(/по .+\u00a0₽$/)
  })

  it('shows kopecks when they are not zero', () => {
    expect(optionText(option({ regular_payment: 123_450, installments: 1, interval: null }))).toBe(
      `В рассрочку: 1 платёж по 1${NBSP}234,50${NBSP}₽`,
    )
  })
})

describe('toCalculator', () => {
  it('skips a wrong option and keeps the others', () => {
    const good = option({ program: 'murabaha' })
    const result = toCalculator([
      { ...option(), installments: 0 },
      { ...option(), interval: 'year' },
      { ...option(), regular_payment: 10.5 },
      { ...option(), title: '   ' },
      'not an option',
      good,
    ])
    expect(result).toEqual([good])
  })

  it('keeps the first answer when a programme repeats', () => {
    const first = option({ program: 'bnpl', title: 'Первый' })
    const second = option({ program: 'bnpl', title: 'Второй' })
    expect(toCalculator([first, second])).toEqual([first])
  })

  it('gives nothing for a list that is not a list', () => {
    expect(toCalculator(null)).toEqual([])
    expect(toCalculator({ options: [] })).toEqual([])
  })
})

describe('loadCalculator', () => {
  const items = [{ variant_id: 'var_1', quantity: 1 }]

  function reply(status: number, body: unknown = {}): Response {
    return new Response(JSON.stringify(body), {
      status,
      headers: { 'content-type': 'application/json' },
    })
  }

  it('posts the lines and returns the options and the validity time', async () => {
    const fetcher = vi.fn(async () =>
      reply(200, { valid_until: '2027-01-10T10:05:00Z', options: [option()] }),
    )
    const result = await loadCalculator(items, new AbortController().signal, fetcher as Fetcher)
    expect(result?.validUntil).toBe('2027-01-10T10:05:00Z')
    expect(result?.options).toHaveLength(1)
    const [url, init] = fetcher.mock.calls[0] as unknown as [string, RequestInit]
    expect(url).toBe('/installment/calculator')
    expect(init.method).toBe('POST')
    expect(JSON.parse(String(init.body))).toEqual({ items })
  })

  it('is null for a 503, an empty list, a broken answer and a network failure', async () => {
    const signal = new AbortController().signal
    expect(await loadCalculator(items, signal, (async () => reply(503)) as Fetcher)).toBeNull()
    expect(
      await loadCalculator(items, signal, (async () => reply(200, { options: [] })) as Fetcher),
    ).toBeNull()
    expect(
      await loadCalculator(items, signal, (async () => reply(200, { options: 'x' })) as Fetcher),
    ).toBeNull()
    expect(
      await loadCalculator(items, signal, (async () => {
        throw new TypeError('fetch failed')
      }) as Fetcher),
    ).toBeNull()
  })
})
