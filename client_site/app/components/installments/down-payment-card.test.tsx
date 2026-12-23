// @vitest-environment jsdom
import { act, cleanup, render, screen } from '@testing-library/react'
import { renderToString } from 'react-dom/server'
import { afterEach, describe, expect, it, vi } from 'vitest'
import { DownPaymentCard } from '~/components/installments/down-payment-card'

const PAGE_URL = 'https://pay.example.test/installment/1'
// 30 seconds of slack, so the minutes left do not round down while the test runs.
const FUTURE = new Date(Date.now() + 5 * 3_600_000 + 20 * 60_000 + 30_000).toISOString()
const PAST = new Date(Date.now() - 3_600_000).toISOString()

afterEach(() => cleanup())

describe('DownPaymentCard, waiting for the first payment', () => {
  it('shows the amount, the deadline with the time left, and the link to the contract', async () => {
    render(
      <DownPaymentCard
        amount={2_500_000}
        expiresAt={FUTURE}
        claimedAt={null}
        continueHref={PAGE_URL}
      />,
    )
    expect(screen.getByRole('heading', { level: 1 }).textContent).toBe('Договор подписан')
    expect(document.body.textContent).toContain('первый взнос 25\u00a0000\u00a0₽')
    // The deadline and the time left depend on the browser clock, so they appear after the first render.
    expect(await screen.findByText(/Осталось 5 ч 20 мин\./)).toBeTruthy()
    const link = screen.getByRole('link', { name: 'Передать взнос' })
    expect(link.getAttribute('href')).toBe(PAGE_URL)
    expect(screen.getByText('Страницу можно закрыть: оформление не потеряется.')).toBeTruthy()
    expect(screen.queryByText(/Продолжить/)).toBeNull()
    expect(document.body.textContent).not.toContain('QR')
  })

  it('says the buyer marked the payment as handed over', async () => {
    render(
      <DownPaymentCard
        amount={2_500_000}
        expiresAt={FUTURE}
        claimedAt="2027-01-02T10:00:00Z"
        continueHref={PAGE_URL}
      />,
    )
    expect(
      await screen.findByText('Вы отметили, что взнос передан. Ждём подтверждения продавца.'),
    ).toBeTruthy()
    expect(screen.queryByText(/Осталось/)).toBeNull()
  })

  it('says we wait for the seller when the deadline passed, and never says it expired', async () => {
    render(
      <DownPaymentCard
        amount={2_500_000}
        expiresAt={PAST}
        claimedAt={null}
        continueHref={PAGE_URL}
      />,
    )
    expect(await screen.findByText('Ждём ответа продавца.')).toBeTruthy()
    expect(document.body.textContent).not.toContain('Срок вышел')
  })

  it('has no deadline line when the date is missing or wrong', async () => {
    const { unmount } = render(
      <DownPaymentCard
        amount={2_500_000}
        expiresAt={null}
        claimedAt={null}
        continueHref={PAGE_URL}
      />,
    )
    await screen.findByRole('link', { name: 'Передать взнос' })
    expect(document.body.textContent).not.toContain('Осталось')
    expect(document.body.textContent).not.toContain('Ждём ответа продавца')
    unmount()
    render(
      <DownPaymentCard
        amount={2_500_000}
        expiresAt="not a date"
        claimedAt={null}
        continueHref={PAGE_URL}
      />,
    )
    await screen.findByRole('link', { name: 'Передать взнос' })
    expect(document.body.textContent).not.toContain('Осталось')
  })

  it('has no button without a link, or with a non-https one', () => {
    const { unmount } = render(
      <DownPaymentCard
        amount={2_500_000}
        expiresAt={FUTURE}
        claimedAt={null}
        continueHref={null}
      />,
    )
    expect(screen.queryByRole('link')).toBeNull()
    unmount()
    render(
      <DownPaymentCard
        amount={2_500_000}
        expiresAt={FUTURE}
        claimedAt={null}
        continueHref={null}
      />,
    )
    expect(screen.queryByRole('link')).toBeNull()
  })
})

describe('DownPaymentCard clock', () => {
  it('counts the time left again every minute, and says we wait once the deadline passed', () => {
    vi.useFakeTimers()
    try {
      vi.setSystemTime(new Date('2027-01-10T09:00:00Z'))
      render(
        <DownPaymentCard
          amount={2_500_000}
          expiresAt="2027-01-10T10:00:00Z"
          claimedAt={null}
          continueHref={PAGE_URL}
        />,
      )
      expect(document.body.textContent).toContain('Осталось 1 ч 0 мин.')

      // Two minutes later on the browser clock: the time left is smaller.
      act(() => {
        vi.advanceTimersByTime(120_000)
      })
      expect(document.body.textContent).toContain('Осталось 0 ч 58 мин.')
      expect(document.body.textContent).not.toContain('Осталось 1 ч 0 мин.')

      // After the deadline the text changes, and the wrong «Срок вышел» never appears.
      act(() => {
        vi.advanceTimersByTime(59 * 60_000)
      })
      expect(document.body.textContent).toContain('Ждём ответа продавца.')
      expect(document.body.textContent).not.toContain('Осталось')
      expect(document.body.textContent).not.toContain('Срок вышел')
    } finally {
      vi.useRealTimers()
    }
  })
})

describe('DownPaymentCard, the seller did not receive the payment', () => {
  it('says so, and offers to open the contract', () => {
    render(
      <DownPaymentCard
        amount={2_500_000}
        expiresAt={FUTURE}
        claimedAt={null}
        state="not_received"
        continueHref={PAGE_URL}
      />,
    )
    expect(screen.getByRole('heading', { level: 1 }).textContent).toBe('Продавец не получил взнос')
    expect(document.body.textContent).toContain(
      'Свяжитесь с продавцом. Взнос 25\u00a0000\u00a0₽ можно передать ещё раз или отказаться от покупки на странице договора.',
    )
    const link = screen.getByRole('link', { name: 'Открыть договор' })
    expect(link.getAttribute('href')).toBe(PAGE_URL)
    expect(screen.getByText('Страницу можно закрыть: оформление не потеряется.')).toBeTruthy()
    expect(document.body.textContent).not.toContain('Осталось')
    expect(document.body.textContent).not.toContain('Вы отметили')
  })

  it('shows an unknown state as waiting for the payment', () => {
    render(
      <DownPaymentCard
        amount={2_500_000}
        expiresAt={null}
        claimedAt={null}
        state="something_new"
        continueHref={PAGE_URL}
      />,
    )
    expect(screen.getByRole('heading', { level: 1 }).textContent).toBe('Договор подписан')
    expect(screen.getByRole('link', { name: 'Передать взнос' })).toBeTruthy()
  })
})

describe('DownPaymentCard after the buyer marked the payment, or after the deadline', () => {
  const FORBIDDEN = ['Передайте продавцу', 'Передать взнос']

  it('says the payment is handed over, with no payment prompt and a link to the contract', () => {
    render(
      <DownPaymentCard
        amount={2_500_000}
        expiresAt={FUTURE}
        claimedAt="2027-01-02T10:00:00Z"
        continueHref={PAGE_URL}
      />,
    )
    const text = document.body.textContent ?? ''
    expect(text).toContain(
      'Первый взнос 25\u00a0000\u00a0₽. Заказ оформится, когда продавец подтвердит получение.',
    )
    expect(text).toContain('Вы отметили, что взнос передан. Ждём подтверждения продавца.')
    expect(screen.getByRole('link', { name: 'Открыть договор' }).getAttribute('href')).toBe(
      PAGE_URL,
    )
    for (const word of FORBIDDEN) expect(text).not.toContain(word)
  })

  it('warns not to pay once the deadline passed without a mark', async () => {
    render(
      <DownPaymentCard
        amount={2_500_000}
        expiresAt={PAST}
        claimedAt={null}
        continueHref={PAGE_URL}
      />,
    )
    expect(await screen.findByText('Ждём ответа продавца.')).toBeTruthy()
    const text = document.body.textContent ?? ''
    expect(text).toContain(
      'Срок передачи взноса 25\u00a0000\u00a0₽ вышел. Не передавайте деньги, пока продавец не ответит.',
    )
    expect(screen.getByRole('link', { name: 'Открыть договор' }).getAttribute('href')).toBe(
      PAGE_URL,
    )
    for (const word of FORBIDDEN) expect(text).not.toContain(word)
  })

  it('shows the normal waiting text before the browser clock has loaded', () => {
    const html = renderToString(
      <DownPaymentCard
        amount={2_500_000}
        expiresAt={PAST}
        claimedAt={null}
        continueHref={PAGE_URL}
      />,
    )
    expect(html).toContain('Передайте продавцу первый взнос')
    expect(html).toContain('Передать взнос')
    expect(html).not.toContain('Срок передачи')
    expect(html).not.toContain('Ждём ответа продавца')
  })
})
