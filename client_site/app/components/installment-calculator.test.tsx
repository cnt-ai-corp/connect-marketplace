// @vitest-environment jsdom
import { cleanup, render, screen, waitFor } from '@testing-library/react'
import { afterEach, describe, expect, it, vi } from 'vitest'
import { InstallmentCalculator } from '~/components/installment-calculator'

const NBSP = '\u00a0'
const ITEMS_A = [{ variant_id: 'var_a', quantity: 1 }]
const ITEMS_B = [{ variant_id: 'var_b', quantity: 1 }]

function option(overrides: Record<string, unknown> = {}) {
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

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { 'content-type': 'application/json' },
  })
}

afterEach(() => {
  cleanup()
  vi.unstubAllGlobals()
  vi.restoreAllMocks()
})

describe('InstallmentCalculator', () => {
  it('shows the down payment text, the full sum with a markup, and one note at the end', async () => {
    vi.stubGlobal(
      'fetch',
      vi.fn(async () =>
        json({
          valid_until: null,
          options: [
            option({ down_payment: 2_500_000, markup: 500_000, total_amount: 3_500_000 }),
            option({ program: 'murabaha', installments: 1, interval: null, markup: 0 }),
          ],
        }),
      ),
    )
    render(<InstallmentCalculator items={ITEMS_A} enabled />)
    await waitFor(() =>
      expect(document.body.textContent).toContain(
        `В рассрочку: первый взнос 25${NBSP}000${NBSP}₽, затем 3 платежа по 10${NBSP}000${NBSP}₽ каждый месяц`,
      ),
    )
    const text = document.body.textContent ?? ''
    expect(text).toContain(`Полная сумма: 35${NBSP}000${NBSP}₽`)
    expect(text).toContain(`В рассрочку: 1 платёж по 10${NBSP}000${NBSP}₽`)
    expect(text.split('Полная сумма').length - 1).toBe(1)
    expect(text.split('Точные условия увидите до подписания').length - 1).toBe(1)
  })

  it('shows kopecks when the amount is not round', async () => {
    vi.stubGlobal(
      'fetch',
      vi.fn(async () =>
        json({
          valid_until: null,
          options: [option({ regular_payment: 123_450, installments: 5, interval: 'week' })],
        }),
      ),
    )
    render(<InstallmentCalculator items={ITEMS_A} enabled />)
    await waitFor(() =>
      expect(document.body.textContent).toContain(
        `В рассрочку: 5 платежей по 1${NBSP}234,50${NBSP}₽ каждую неделю`,
      ),
    )
  })

  it('skips a wrong option and shows the others', async () => {
    vi.stubGlobal(
      'fetch',
      vi.fn(async () =>
        json({
          valid_until: null,
          options: [option({ installments: 0 }), option({ program: 'murabaha', installments: 2 })],
        }),
      ),
    )
    render(<InstallmentCalculator items={ITEMS_A} enabled />)
    expect(await screen.findByText(/2 платежа/)).toBeTruthy()
    expect(screen.queryByText(/0 платежей/)).toBeNull()
  })

  it.each([
    ['an empty list', async () => json({ valid_until: null, options: [] })],
    ['a 503', async () => json({ error: 'unavailable' }, 503)],
    [
      'a network failure',
      async () => {
        throw new TypeError('fetch failed')
      },
    ],
  ])('shows no block for %s', async (_name, reply) => {
    const fetchMock = vi.fn(reply)
    vi.stubGlobal('fetch', fetchMock)
    const { container } = render(<InstallmentCalculator items={ITEMS_A} enabled />)
    await waitFor(() => expect(fetchMock).toHaveBeenCalledTimes(1))
    await new Promise((resolve) => setTimeout(resolve, 20))
    expect(container.textContent).toBe('')
    expect(document.body.textContent).not.toContain('Ошибка')
  })

  it('asks for nothing when the installment is not available', async () => {
    const fetchMock = vi.fn(async () => json({ valid_until: null, options: [option()] }))
    vi.stubGlobal('fetch', fetchMock)
    const { container } = render(<InstallmentCalculator items={ITEMS_A} enabled={false} />)
    await new Promise((resolve) => setTimeout(resolve, 400))
    expect(fetchMock).not.toHaveBeenCalled()
    expect(container.textContent).toBe('')
  })

  it('drops the old sum when the variant changes, and never shows a late answer for the old one', async () => {
    let resolveA: (value: Response) => void = () => {}
    const fetchMock = vi.fn((_input: string, init?: RequestInit) => {
      const body = JSON.parse(String(init?.body)) as { items: Array<{ variant_id: string }> }
      if (body.items[0]?.variant_id === 'var_a') {
        return new Promise<Response>((resolve) => {
          resolveA = resolve
        })
      }
      return Promise.resolve(
        json({ valid_until: null, options: [option({ title: 'Для второго', installments: 4 })] }),
      )
    })
    vi.stubGlobal('fetch', fetchMock)

    const { rerender } = render(<InstallmentCalculator items={ITEMS_A} enabled />)
    await waitFor(() => expect(fetchMock).toHaveBeenCalledTimes(1))

    rerender(<InstallmentCalculator items={ITEMS_B} enabled />)
    expect(await screen.findByText(/4 платежа/)).toBeTruthy()

    // The first variant's answer arrives last: it must not replace the shown options.
    resolveA(json({ valid_until: null, options: [option({ installments: 9 })] }))
    await new Promise((resolve) => setTimeout(resolve, 20))
    expect(screen.queryByText(/9 платежей/)).toBeNull()
    expect(screen.getByText(/4 платежа/)).toBeTruthy()
  })

  it('removes the old options at once when the variant changes, before any new answer', async () => {
    const fetchMock = vi.fn(async () => json({ valid_until: null, options: [option()] }))
    vi.stubGlobal('fetch', fetchMock)
    const { rerender, container } = render(<InstallmentCalculator items={ITEMS_A} enabled />)
    expect(await screen.findByText(/3 платежа/)).toBeTruthy()
    rerender(<InstallmentCalculator items={ITEMS_B} enabled />)
    expect(container.textContent).toBe('')
  })
})
