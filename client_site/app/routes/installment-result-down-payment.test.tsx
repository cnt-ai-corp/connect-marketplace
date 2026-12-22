// @vitest-environment jsdom
import { act, cleanup, render, screen } from '@testing-library/react'
import { createElement } from 'react'
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import type { InstallmentState } from '~/lib/installment.server'
import InstallmentResultPage from '~/routes/installment-result'

const { loader, clearCart, readStatus } = vi.hoisted(() => ({
  loader: { view: null as unknown },
  clearCart: vi.fn(),
  readStatus: vi.fn(),
}))

vi.mock('react-router', async (importOriginal) => ({
  ...(await importOriginal<typeof import('react-router')>()),
  useLoaderData: () => ({ view: loader.view }),
  useRouteLoaderData: () => undefined,
}))
vi.mock('~/lib/cart', () => ({ useCart: () => ({ clear: clearCart }) }))
vi.mock('~/lib/installment-key', () => ({ forgetAttempt: () => {} }))
vi.mock('~/lib/installment.server', () => ({
  installmentStatus: async () => null,
  readInstallmentToken: () => null,
  readPreviewCode: () => null,
}))
vi.mock('~/lib/installment-poll', async (importOriginal) => ({
  ...(await importOriginal<typeof import('~/lib/installment-poll')>()),
  readStatus,
}))

const PAGE_URL = 'https://pay.example.test/installment/1'

const WAITING: InstallmentState = {
  status: 'finishing',
  order_number: null,
  total: null,
  currency: null,
  continue_url: PAGE_URL,
  down_payment: { amount: 2_500_000, expires_at: null, claimed_at: null },
}

describe('installment result page while the down payment is awaited', () => {
  beforeEach(() => {
    vi.useFakeTimers({ shouldAdvanceTime: true })
    clearCart.mockClear()
    readStatus.mockReset()
    loader.view = WAITING
  })

  afterEach(() => {
    cleanup()
    vi.useRealTimers()
  })

  it('clears the cart and shows the order once the seller confirms the payment', async () => {
    readStatus.mockResolvedValue({
      kind: 'view',
      view: { ...WAITING, status: 'completed', order_number: 'MV-100', down_payment: null },
    })
    render(createElement(InstallmentResultPage))
    expect(screen.getByRole('link', { name: 'Передать взнос' })).toBeTruthy()

    await act(async () => {
      await vi.advanceTimersByTimeAsync(60_000)
    })

    expect(readStatus).toHaveBeenCalledTimes(1)
    expect(screen.getByText('Заказ оформлен в рассрочку')).toBeTruthy()
    expect(clearCart).toHaveBeenCalledTimes(1)
  })

  it('keeps the cart when the seller declines', async () => {
    readStatus.mockResolvedValue({
      kind: 'view',
      view: { ...WAITING, status: 'declined', down_payment: null },
    })
    render(createElement(InstallmentResultPage))
    await act(async () => {
      await vi.advanceTimersByTimeAsync(60_000)
    })
    expect(screen.getByText('Вернуться в корзину')).toBeTruthy()
    expect(clearCart).not.toHaveBeenCalled()
  })

  it('keeps the payment card when the status request fails', async () => {
    readStatus.mockResolvedValue({ kind: 'failed' })
    render(createElement(InstallmentResultPage))
    await act(async () => {
      await vi.advanceTimersByTimeAsync(60_000)
    })
    expect(readStatus).toHaveBeenCalledTimes(1)
    expect(screen.getByRole('heading', { level: 1 }).textContent).toBe('Договор подписан')
    expect(screen.getByRole('link', { name: 'Передать взнос' })).toBeTruthy()
    expect(document.body.textContent).not.toContain('Оформление ещё проверяется')
  })
})
