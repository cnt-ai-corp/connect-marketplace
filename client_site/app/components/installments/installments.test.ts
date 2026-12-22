import { createElement } from 'react'
import { renderToStaticMarkup } from 'react-dom/server'
import { describe, expect, it } from 'vitest'
import { InstallmentDeclined } from '~/components/installments/installment-declined'
import { InstallmentOption } from '~/components/installments/installment-option'
import { InstallmentResult } from '~/components/installments/installment-result'
import { PriceRows } from '~/components/installments/price-rows'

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

describe('price rows', () => {
  // Копейки: 5 088 000 итого, наценка 288 000 → цена 48 000, наценка 2 880, итого 50 880 ₽.
  const TOTAL = 5088000
  const MARKUP = 288000

  it('shows the price before markup, the markup and the total in roubles', () => {
    const markup = html(createElement(PriceRows, { totalAmount: TOTAL, markup: MARKUP }))
    expect(markup).toContain('48\u00a0000\u00a0₽')
    expect(markup).toContain('2\u00a0880\u00a0₽')
    expect(markup).toContain('50\u00a0880\u00a0₽')
    expect(markup).toContain('Цена')
    expect(markup).toContain('Наценка')
    expect(markup).toContain('Итого')
  })

  it('writes «Нет» for a zero markup, and the price equals the total', () => {
    const markup = html(createElement(PriceRows, { totalAmount: TOTAL, markup: 0 }))
    expect(markup).toContain('Нет')
    expect(markup.split('50\u00a0880\u00a0₽').length - 1).toBe(2)
  })

  it('shows the same rows inside an option card', () => {
    const markup = html(
      createElement(InstallmentOption, {
        ...OPTION,
        example: { ...OPTION.example, totalAmount: TOTAL, markup: MARKUP },
      }),
    )
    expect(markup).toContain('48\u00a0000\u00a0₽')
    expect(markup).toContain('Пример, срок вы выберете на следующем шаге')
  })

  it('shows the total once in the result summary', () => {
    const markup = html(
      createElement(InstallmentResult, {
        merchantReference: 'R-7',
        summary: { ...SUMMARY, totalAmount: TOTAL, markup: MARKUP },
        continueUrl: '',
      }),
    )
    expect(markup.split('Итого').length - 1).toBe(1)
    expect(markup).toContain('48\u00a0000\u00a0₽')
    expect(markup).toContain('50\u00a0880\u00a0₽')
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
