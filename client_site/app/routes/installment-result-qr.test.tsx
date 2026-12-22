// @vitest-environment jsdom
import { act, createElement } from 'react'
import { createRoot, type Root } from 'react-dom/client'
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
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

const PAGE_URL = 'https://pay.example.test/installment/1'
const QR_URL = 'https://pay.example.test/qr/1'
const waitingView = {
  status: 'waiting',
  order_number: null,
  total: null,
  currency: null,
  continue_url: PAGE_URL,
  qr_url: QR_URL,
} as InstallmentState

let container: HTMLDivElement
let root: Root
let fetchMock: ReturnType<typeof vi.fn>

const json = (body: unknown) =>
  new Response(JSON.stringify(body), {
    status: 200,
    headers: { 'content-type': 'application/json' },
  })

async function mount(view: InstallmentState) {
  loader.view = view
  container = document.createElement('div')
  document.body.appendChild(container)
  root = createRoot(container)
  await act(async () => {
    root.render(createElement(InstallmentResultPage))
  })
}

// The page checks when the tab becomes visible: the test uses that to start a check at once.
async function checkNow() {
  await act(async () => {
    document.dispatchEvent(new Event('visibilitychange'))
  })
}

function buttons(label: string): HTMLButtonElement[] {
  return [...container.querySelectorAll('button')].filter((b) => b.textContent === label)
}

describe('installment result page, live QR', () => {
  beforeEach(() => {
    ;(globalThis as { IS_REACT_ACT_ENVIRONMENT?: boolean }).IS_REACT_ACT_ENVIRONMENT = true
    fetchMock = vi.fn()
    vi.stubGlobal('fetch', fetchMock)
  })

  afterEach(async () => {
    await act(async () => root.unmount())
    container.remove()
    vi.useRealTimers()
    vi.unstubAllGlobals()
  })

  it('keeps the code on screen when the status check fails, and a refresh runs a new check', async () => {
    fetchMock.mockRejectedValue(new TypeError('offline'))
    await mount(waitingView)
    await checkNow()

    await vi.waitFor(() => expect(container.textContent).toContain('Нет связи'))
    expect(container.querySelector('[role="img"]')).not.toBeNull()
    expect(container.textContent).not.toContain('Не удалось обновить статус')
    expect(container.innerHTML).not.toContain(QR_URL)
    expect(buttons('Обновить')).toHaveLength(1)
    expect(fetchMock).toHaveBeenCalledTimes(1)

    await act(async () => {
      buttons('Обновить')[0]?.click()
    })
    expect(fetchMock).toHaveBeenCalledTimes(2)
  })

  it('offers a status refresh after two minutes, with the code still on screen', async () => {
    vi.useFakeTimers({ toFake: ['setTimeout', 'clearTimeout'] })
    fetchMock.mockResolvedValue(json(waitingView))
    await mount(waitingView)

    await act(async () => {
      vi.advanceTimersByTime(120_000)
    })

    expect(container.querySelector('[role="img"]')).not.toBeNull()
    expect(buttons('Обновить статус')).toHaveLength(1)
    expect(container.textContent).not.toContain('Оформление ещё проверяется')
    expect(container.textContent).not.toContain('Не удалось обновить статус')
  })

  it('removes the code once the server reports the contract completed', async () => {
    fetchMock.mockResolvedValue(
      json({ status: 'completed', order_number: 'R-1042', total: null, currency: null }),
    )
    await mount(waitingView)
    await checkNow()

    await vi.waitFor(() => expect(container.textContent).toContain('Заказ оформлен в рассрочку'))
    expect(container.querySelector('[role="img"]')).toBeNull()
  })
})
