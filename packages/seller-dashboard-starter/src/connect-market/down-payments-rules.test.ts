import { describe, expect, it } from 'vitest'
import { downPaymentStatus, formatKopecks, formatTotal, itemsText } from './down-payments-rules'

const NOW = Date.parse('2026-12-02T00:00:00Z')

describe('formatKopecks', () => {
  it('shows a whole amount without kopecks', () => {
    expect(formatKopecks(200000, 'USD', 'en-US')).toBe('$2,000')
  })

  it('shows kopecks when the amount has them', () => {
    expect(formatKopecks(123450, 'USD', 'en-US')).toBe('$1,234.50')
  })
})

describe('formatTotal', () => {
  it('drops zero kopecks', () => {
    expect(formatTotal('1990.00', 'USD', 'en-US')).toBe('$1,990')
  })

  it('shows kopecks when they are not zero', () => {
    expect(formatTotal('1990.50', 'USD', 'en-US')).toBe('$1,990.50')
  })

  it('returns the original text when it is not a number', () => {
    expect(formatTotal('abc', 'USD', 'en-US')).toBe('abc')
  })
})

describe('downPaymentStatus', () => {
  const base = { state: 'awaiting' as const, claimed_at: null, expires_at: null }

  it('returns waiting for an open payment with no deadline', () => {
    expect(downPaymentStatus(base, NOW)).toBe('waiting')
  })

  it('returns overdue when the deadline has passed', () => {
    expect(downPaymentStatus({ ...base, expires_at: '2026-12-01T00:00:00Z' }, NOW)).toBe('overdue')
  })

  it('returns overdue when the deadline is exactly now', () => {
    expect(downPaymentStatus({ ...base, expires_at: '2026-12-02T00:00:00Z' }, NOW)).toBe('overdue')
  })

  it('returns claimed when the customer has said they paid', () => {
    expect(downPaymentStatus({ ...base, claimed_at: '2026-12-01T10:00:00Z' }, NOW)).toBe('claimed')
  })

  it('returns not_received when the seller has answered', () => {
    expect(downPaymentStatus({ ...base, state: 'not_received' }, NOW)).toBe('not_received')
  })

  it('ranks not_received above a claim', () => {
    expect(
      downPaymentStatus(
        { state: 'not_received', claimed_at: '2026-12-01T10:00:00Z', expires_at: null },
        NOW,
      ),
    ).toBe('not_received')
  })

  it('ranks a claim above a passed deadline', () => {
    expect(
      downPaymentStatus(
        {
          state: 'awaiting',
          claimed_at: '2026-12-01T10:00:00Z',
          expires_at: '2026-12-01T00:00:00Z',
        },
        NOW,
      ),
    ).toBe('claimed')
  })

  it('returns waiting when there is no deadline', () => {
    expect(downPaymentStatus({ ...base, expires_at: null }, NOW)).toBe('waiting')
  })
})

describe('itemsText', () => {
  it('writes one item without a count', () => {
    expect(itemsText([{ name: 'Item A', quantity: 1 }])).toBe('Item A')
  })

  it('writes a count above one', () => {
    expect(itemsText([{ name: 'Item A', quantity: 2 }])).toBe('Item A × 2')
  })

  it('joins several items with commas', () => {
    expect(
      itemsText([
        { name: 'Item A', quantity: 1 },
        { name: 'Item B', quantity: 3 },
      ]),
    ).toBe('Item A, Item B × 3')
  })

  it('returns an empty text for an empty list', () => {
    expect(itemsText([])).toBe('')
  })
})

describe('connect_market.down_payments in every locale', () => {
  const raw = import.meta.glob('../../../../deploy/connect-market/dashboard-brand/locales/*.json', {
    query: '?raw',
    import: 'default',
    eager: true,
  }) as Record<string, string>

  function flatten(node: unknown, prefix = ''): Record<string, string> {
    const out: Record<string, string> = {}
    for (const [key, value] of Object.entries(node as Record<string, unknown>)) {
      const path = prefix ? `${prefix}.${key}` : key
      if (typeof value === 'string') out[path] = value
      else Object.assign(out, flatten(value, path))
    }
    return out
  }

  const locales = Object.entries(raw).map(([file, text]) => {
    const json = JSON.parse(text)
    return { file, strings: flatten(json.connect_market.down_payments) }
  })

  it('has ten locale files', () => {
    expect(locales).toHaveLength(10)
  })

  it('has the same keys in every file', () => {
    const keys = Object.keys(locales[0].strings).sort()
    for (const { file, strings } of locales) {
      expect(Object.keys(strings).sort(), file).toEqual(keys)
    }
  })

  it('has the same placeholders in every file', () => {
    const placeholders = (text: string) => (text.match(/\{\{[^}]+\}\}/g) ?? []).sort()
    const reference = locales[0].strings
    for (const { file, strings } of locales) {
      for (const key of Object.keys(reference)) {
        expect(placeholders(strings[key]), `${file} ${key}`).toEqual(placeholders(reference[key]))
      }
    }
  })
})
