import {
  InstallmentDeclined,
  InstallmentOption,
  InstallmentResult,
} from '@cnt-ai/connect-installments'
import { createElement } from 'react'
import { renderToStaticMarkup } from 'react-dom/server'
import { describe, expect, it } from 'vitest'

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
  it('is a radio input with the name and value, checked when chosen', () => {
    const markup = html(createElement(InstallmentOption, OPTION))
    expect(markup).toContain('type="radio"')
    expect(markup).toContain('name="program"')
    expect(markup).toContain('value="bnpl"')
    expect(markup).toMatch(/<input[^>]*checked=""/)
  })

  it('is unchecked and disabled when asked', () => {
    const markup = html(
      createElement(InstallmentOption, { ...OPTION, checked: false, disabled: true }),
    )
    expect(markup).not.toMatch(/<input[^>]*checked=""/)
    expect(markup).toMatch(/<input[^>]*disabled=""/)
  })

  it('shows no markup line when the markup is zero', () => {
    const markup = html(createElement(InstallmentOption, OPTION))
    expect(markup).not.toContain('Наценка')
  })

  it('shows the markup together with the total when the markup is above zero', () => {
    const markup = html(
      createElement(InstallmentOption, {
        ...OPTION,
        example: { ...OPTION.example, markup: 288000, totalAmount: 5088000 },
      }),
    )
    expect(markup).toContain('Наценка 2\u00a0880\u00a0₽, итого 50\u00a0880\u00a0₽')
  })
})

describe('InstallmentResult', () => {
  it('shows the order number and the partner from the summary', () => {
    const markup = html(
      createElement(InstallmentResult, {
        merchantReference: 'R-1042',
        summary: SUMMARY,
        continueUrl: 'https://shop.test/catalog',
      }),
    )
    expect(markup).toContain('Заказ R-1042 оформлен в рассрочку')
    expect(markup).toContain('Партнёр')
  })

  it('shows the continue link only for an https address', () => {
    const secure = html(
      createElement(InstallmentResult, {
        merchantReference: 'R-1',
        summary: SUMMARY,
        continueUrl: 'https://shop.test/catalog',
      }),
    )
    expect(secure).toContain('href="https://shop.test/catalog"')
    expect(secure).toContain('Продолжить покупки')

    for (const continueUrl of ['http://shop.test/catalog', '/catalog', 'javascript:alert(1)']) {
      const markup = html(
        createElement(InstallmentResult, {
          merchantReference: 'R-1',
          summary: SUMMARY,
          continueUrl,
        }),
      )
      expect(markup).not.toContain('href=')
    }
  })
})

describe('InstallmentDeclined', () => {
  it('offers the resume link in the open state when the address is https', () => {
    const markup = html(
      createElement(InstallmentDeclined, { state: 'open', resumeUrl: 'https://pay.test/x' }),
    )
    expect(markup).toContain('href="https://pay.test/x"')
    expect(markup).toContain('Продолжить')
  })

  it('offers no link in the open state without an address or with a non-https one', () => {
    for (const resumeUrl of [undefined, 'http://pay.test/x', '/x']) {
      const markup = html(createElement(InstallmentDeclined, { state: 'open', resumeUrl }))
      expect(markup).not.toContain('href=')
      expect(markup).not.toContain('Продолжить')
    }
  })

  it('says the purchase is being checked, with no payment button, in the processing state', () => {
    const markup = html(createElement(InstallmentDeclined, { state: 'processing' }))
    expect(markup).toContain('Оформление проверяется')
    expect(markup).not.toContain('href=')
  })

  it('says the order is kept and offers no payment button in the closed state', () => {
    const markup = html(createElement(InstallmentDeclined, { state: 'closed' }))
    expect(markup).toContain('Выберите другой способ оплаты.')
    expect(markup).not.toContain('href=')
  })
})
