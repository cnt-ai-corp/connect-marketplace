import { createElement } from 'react'
import { renderToString } from 'react-dom/server'
import { beforeEach, describe, expect, it, vi } from 'vitest'
import type { InstallmentState } from '~/lib/installment.server'
import InstallmentResultPage from '~/routes/installment-result'

const { loader } = vi.hoisted(() => ({ loader: { view: null as unknown } }))

vi.mock('react-router', async (importOriginal) => ({
  ...(await importOriginal<typeof import('react-router')>()),
  useLoaderData: () => ({ view: loader.view }),
  useRouteLoaderData: () => undefined,
}))
vi.mock('~/lib/cart', () => ({ useCart: () => ({ clear: () => {} }) }))
vi.mock('~/lib/installment-key', () => ({ forgetAttempt: () => {} }))
vi.mock('~/lib/installment.server', () => ({
  installmentStatus: async () => null,
  readInstallmentToken: () => null,
  readPreviewCode: () => null,
}))
vi.mock('@cnt-ai/connect-installments', async (importOriginal) => {
  const { createElement } = await import('react')
  return {
    ...(await importOriginal<typeof import('@cnt-ai/connect-installments')>()),
    InstallmentDeclined: ({ state }: { state: string }) =>
      createElement('p', null, `Блок отказа (${state})`),
    InstallmentResult: () => createElement('p', null, 'Итог'),
  }
})

const PAGE_URL = 'https://pay.example.test/installment/1'
const QR_URL = 'https://pay.example.test/qr/1'

function render(view: Partial<InstallmentState> & { status: InstallmentState['status'] }) {
  loader.view = { order_number: null, total: null, currency: null, ...view }
  return renderToString(createElement(InstallmentResultPage))
}

describe('installment result page', () => {
  beforeEach(() => {
    loader.view = null
  })

  it('says the deadline passed and offers to start again, without a refusal', () => {
    const html = render({ status: 'declined', expired: true })
    expect(html).toContain('Срок вышел')
    expect(html).toContain('<a href="/installment"')
    expect(html).toContain('Создать заново')
    expect(html).not.toContain('Блок отказа')
    expect(html).not.toContain('не одобрено')
    expect(html).not.toContain('Рассрочка не оформлена')
  })

  it('keeps the plain declined view for a refusal', () => {
    const html = render({ status: 'declined' })
    expect(html).toContain('Блок отказа (closed)')
    expect(html).toContain('href="/cart"')
    expect(html).not.toContain('Срок вышел')
    expect(html).not.toContain('Создать заново')
  })

  it('offers to continue at the received https address when the purchase is not finished', () => {
    const html = render({
      status: 'finishing',
      awaiting_customer: true,
      continue_url: PAGE_URL,
    })
    expect(html).toContain('Оформление не закончено')
    expect(html).toContain(`<a href="${PAGE_URL}"`)
    expect(html).toContain('Продолжить')
  })

  it('shows no continue link without an address or with a non-https one', () => {
    const none = render({ status: 'finishing', awaiting_customer: true })
    expect(none).toContain('Оформление не закончено')
    expect(none).not.toContain('Продолжить')

    const insecure = render({
      status: 'finishing',
      awaiting_customer: true,
      continue_url: 'http://pay.example.test/installment/1',
    })
    expect(insecure).not.toContain('Продолжить')
    expect(insecure).not.toContain('http://pay.example.test')
  })

  it('shows the checking text for finishing without the new field', () => {
    const html = render({ status: 'finishing', continue_url: PAGE_URL })
    expect(html).toContain('Оформление проверяется')
    expect(html).not.toContain('Продолжить')
  })

  it('draws the QR code while the buyer must sign, and links only to the payment page', () => {
    const html = render({ status: 'waiting', continue_url: PAGE_URL, qr_url: QR_URL })
    expect(html).toContain('role="img"')
    expect(html).toContain('Наведите камеру телефона на код.')
    expect(html).toContain(`href="${PAGE_URL}"`)
    expect(html).not.toContain('Блок отказа')
    expect(html).not.toContain(QR_URL)
    expect(html).not.toMatch(/href="[^"]*\/qr\//)
  })

  it('draws the QR code for a finishing contract that waits for the buyer', () => {
    const html = render({
      status: 'finishing',
      awaiting_customer: true,
      continue_url: PAGE_URL,
      qr_url: QR_URL,
    })
    expect(html).toContain('role="img"')
    expect(html).toContain('Закрыли страницу на телефоне?')
    expect(html).not.toContain('Продолжить')
    expect(html).not.toContain(QR_URL)
  })

  it('keeps the old waiting block when no QR address came', () => {
    const html = render({ status: 'waiting', continue_url: PAGE_URL })
    expect(html).toContain('Блок отказа (open)')
    expect(html).not.toContain('role="img"')
  })

  it('draws no QR code for a finishing contract that does not wait for the buyer', () => {
    const html = render({ status: 'finishing', continue_url: PAGE_URL, qr_url: QR_URL })
    expect(html).not.toContain('role="img"')
    expect(html).not.toContain(QR_URL)
  })

  it('says the contract was returned, with the order number when there is one', () => {
    const withNumber = render({ status: 'completed', order_number: 'R-1042', returned: true })
    expect(withNumber).toContain('Возврат оформлен')
    expect(withNumber).toContain(
      'Номер заказа: R-1042. Первый взнос, если вы его передавали, возвращает продавец. Остальное уплаченное возвращает партнёр рассрочки.',
    )
    expect(withNumber).not.toContain('Заказ оформлен')

    const withoutNumber = render({ status: 'completed', returned: true })
    expect(withoutNumber).toContain(
      'Первый взнос, если вы его передавали, возвращает продавец. Остальное уплаченное возвращает партнёр рассрочки.',
    )
    expect(withoutNumber).not.toContain('Номер заказа')
  })
})
