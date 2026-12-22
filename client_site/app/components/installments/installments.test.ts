import { createElement } from 'react'
import { renderToStaticMarkup } from 'react-dom/server'
import { describe, expect, it } from 'vitest'
import { InstallmentDeclined } from '~/components/installments/installment-declined'
import { InstallmentOption } from '~/components/installments/installment-option'
import { InstallmentResult } from '~/components/installments/installment-result'

const SCHEDULE = [
  { n: 1, dueDate: '2026-01-05', amount: 600000 },
  { n: 2, dueDate: '2026-01-19', amount: 600000 },
]

const OPTION = {
  program: 'bnpl' as const,
  title: 'Рассрочка без наценки',
  subtitle: '2 платежа, вы платите цену товара',
  example: {
    planTitle: 'План 2',
    downPayment: 600000,
    markup: 0,
    totalAmount: 1200000,
    schedule: SCHEDULE,
  },
  name: 'program',
  value: 'bnpl',
  checked: true,
}

const SUMMARY = {
  partnerTitle: 'Партнёр',
  program: 'murabaha' as const,
  planTitle: 'План 2',
  downPayment: 600000,
  markup: 5000,
  regularPayment: 600000,
  lastDueDate: '2026-01-19',
  totalAmount: 1205000,
  schedule: SCHEDULE,
}

function html(element: Parameters<typeof renderToStaticMarkup>[0]) {
  return renderToStaticMarkup(element)
}

describe('InstallmentOption', () => {
  it('is a real radio input, checked when chosen, with the schedule and the example note', () => {
    const markup = html(createElement(InstallmentOption, OPTION))
    expect(markup).toContain('type="radio"')
    expect(markup).toContain('name="program"')
    expect(markup).toContain('value="bnpl"')
    expect(markup).toMatch(/<input[^>]*checked=""/)
    expect(markup).toContain('Пример, срок вы выберете на следующем шаге')
    expect(markup).toContain('5 января')
    expect(markup).toContain('19 января')
  })

  it('is unchecked and disabled when asked', () => {
    const markup = html(
      createElement(InstallmentOption, { ...OPTION, checked: false, disabled: true }),
    )
    expect(markup).not.toMatch(/<input[^>]*checked=""/)
    expect(markup).toMatch(/<input[^>]*disabled=""/)
  })
})

describe('InstallmentResult', () => {
  it('shows the order, the partner, the schedule and the total from the summary', () => {
    const markup = html(
      createElement(InstallmentResult, {
        merchantReference: 'R-1042',
        summary: SUMMARY,
        continueUrl: '',
      }),
    )
    expect(markup).toContain('Заказ R-1042 оформлен в рассрочку')
    expect(markup).toContain('Партнёр: Партнёр')
    expect(markup).toContain('19 января')
    expect(markup).not.toContain('Продолжить')
  })

  it('shows the continue link only when one is given', () => {
    const markup = html(
      createElement(InstallmentResult, {
        merchantReference: 'R-1',
        summary: SUMMARY,
        continueUrl: 'https://pay.test/x',
      }),
    )
    expect(markup).toContain('href="https://pay.test/x"')
    expect(markup).toContain('Продолжить')
  })
})

describe('InstallmentDeclined', () => {
  it('offers the resume link only in the open state and only when a URL is given', () => {
    expect(
      html(createElement(InstallmentDeclined, { state: 'open', resumeUrl: 'https://pay.test/x' })),
    ).toContain('href="https://pay.test/x"')
    expect(html(createElement(InstallmentDeclined, { state: 'open' }))).not.toContain('href=')
  })

  it('says the purchase is being checked, with no payment button, in the processing state', () => {
    const markup = html(createElement(InstallmentDeclined, { state: 'processing' }))
    expect(markup).toContain('Оформление проверяется')
    expect(markup).not.toContain('href=')
  })

  it('says the order is kept and offers the cart in the closed state', () => {
    const markup = html(createElement(InstallmentDeclined, { state: 'closed' }))
    expect(markup).toContain('Заказ сохранён. Выберите другой способ.')
    expect(markup).toContain('href="/cart"')
  })
})
