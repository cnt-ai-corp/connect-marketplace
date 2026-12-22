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
vi.mock('@cnt-ai/connect-installments', async () => {
  const { createElement } = await import('react')
  return {
    InstallmentDeclined: ({ state }: { state: string }) =>
      createElement('p', null, `Блок отказа (${state})`),
    InstallmentResult: () => createElement('p', null, 'Итог'),
  }
})

const PAGE_URL = 'https://pay.example.test/installment/1'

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
})
