// @vitest-environment jsdom
import { act, createElement, type ReactNode } from 'react'
import { createRoot, type Root } from 'react-dom/client'
import { renderToString } from 'react-dom/server'
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import { loadPrograms, startUntilKnown } from '~/lib/installment-request'
import type { ProgramView } from '~/lib/installment-view'
import Installment from '~/routes/installment'

const { cartLines, programs } = vi.hoisted(() => {
  const list: ProgramView[] = [
    {
      program: 'bnpl',
      title: 'Три платежа',
      subtitle: 'Без переплаты',
      example: {
        planTitle: 'Пример',
        downPayment: 0,
        markup: 0,
        totalAmount: 1000,
        schedule: [],
      },
    },
  ]
  return {
    cartLines: [
      {
        variantId: 'v1',
        quantity: 1,
        name: 'Товар',
        priceMinor: 1000,
        image: '',
        productSlug: 'p',
      },
    ],
    programs: list,
  }
})

vi.mock('react-router', async (importOriginal) => ({
  ...(await importOriginal<typeof import('react-router')>()),
  Link: ({ to, children }: { to: string; children?: ReactNode }) =>
    createElement('a', { href: to }, children),
}))
vi.mock('~/lib/cart', () => ({ useCart: () => ({ lines: cartLines, totalMinor: 1000, count: 1 }) }))
vi.mock('~/lib/installment-request', () => ({ loadPrograms: vi.fn(), startUntilKnown: vi.fn() }))
vi.mock('~/lib/installment-form', () => ({
  checkContact: () => ({
    ok: true,
    contact: { name: 'Имя', phone: '+70000000000', address: 'Город, улица', comment: '' },
  }),
}))
vi.mock('~/lib/installment-key', () => ({
  currentAttempt: () => ({ key: 'key-1', replaces: [] }),
  isCurrentAttempt: () => true,
  settleAttempt: () => {},
}))
vi.mock('@cnt-ai/connect-installments', async () => {
  const { createElement } = await import('react')
  return {
    InstallmentOption: ({ title }: { title: string }) => createElement('span', null, title),
  }
})

const PAGE_URL = 'https://pay.example.test/installment/1'
const assign = vi.fn()

let container: HTMLDivElement
let root: Root

async function wait(ms: number) {
  await act(async () => {
    await vi.advanceTimersByTimeAsync(ms)
  })
}

function text() {
  return container.textContent ?? ''
}

function render() {
  return act(async () => {
    root.render(createElement(Installment))
  })
}

function submit() {
  container
    .querySelector('form')
    ?.dispatchEvent(new Event('submit', { bubbles: true, cancelable: true }))
}

// The page can be checked in a DOM only: the package runs this file with jsdom or happy-dom.
describe('installment page while it waits', () => {
  beforeEach(() => {
    ;(globalThis as { IS_REACT_ACT_ENVIRONMENT?: boolean }).IS_REACT_ACT_ENVIRONMENT = true
    vi.useFakeTimers()
    // A real navigation is not wanted here: the page only asks the browser to go to the address.
    vi.stubGlobal('location', { href: 'https://movlaev.test/installment', assign })
    container = document.createElement('div')
    document.body.append(container)
    root = createRoot(container)
  })

  afterEach(() => {
    act(() => root.unmount())
    container.remove()
    vi.useRealTimers()
    vi.unstubAllGlobals()
    vi.clearAllMocks()
    Reflect.deleteProperty(window, 'matchMedia')
  })

  it('shows the loading text after 1 s and the slow text with retry after 6 s; retry starts again', async () => {
    vi.mocked(loadPrograms).mockReturnValue(new Promise(() => {}))
    await render()
    expect(text()).not.toContain('Загружаем условия рассрочки…')
    await wait(1000)
    expect(text()).toContain('Загружаем условия рассрочки…')
    await wait(5000)
    expect(text()).toContain('Соединение медленное.')
    const retry = [...container.querySelectorAll('button')].find(
      (b) => b.textContent === 'Повторить',
    )
    expect(retry).toBeDefined()
    await act(async () => {
      retry?.click()
    })
    expect(loadPrograms).toHaveBeenCalledTimes(2)
    expect(text()).not.toContain('Соединение медленное.')
    await wait(1000)
    expect(text()).toContain('Загружаем условия рассрочки…')
  })

  it('shows no loading text when the list answers within 1 s', async () => {
    vi.mocked(loadPrograms).mockResolvedValue(programs)
    await render()
    await wait(1000)
    expect(text()).not.toContain('Загружаем условия рассрочки…')
    expect(text()).toContain('Три платежа')
  })

  it('shows the opening text at once, the slow text after 6 s, no retry, and one send', async () => {
    vi.mocked(loadPrograms).mockResolvedValue(programs)
    vi.mocked(startUntilKnown).mockReturnValue(new Promise(() => {}))
    await render()
    await act(async () => submit())
    expect(text()).toContain('Открываем страницу рассрочки…')
    await wait(6000)
    expect(text()).toContain('Соединение медленное. Продолжаем оформление.')
    expect(
      [...container.querySelectorAll('button')].some((b) => b.textContent === 'Повторить'),
    ).toBe(false)
    expect(startUntilKnown).toHaveBeenCalledTimes(1)
  })

  it('links to the received address when the page is still open after 6 s', async () => {
    vi.mocked(loadPrograms).mockResolvedValue(programs)
    vi.mocked(startUntilKnown).mockResolvedValue({ kind: 'redirect', url: PAGE_URL, qr: false })
    await render()
    await act(async () => submit())
    await wait(5999)
    expect(container.querySelector(`a[href="${PAGE_URL}"]`)).toBeNull()
    await wait(1)
    const link = container.querySelector(`a[href="${PAGE_URL}"]`)
    expect(link?.textContent).toBe('Перейти к рассрочке')
    expect(assign).toHaveBeenCalledWith(PAGE_URL)
  })

  it('hides the link and enables the submit button after a page is restored from the cache', async () => {
    vi.mocked(loadPrograms).mockResolvedValue(programs)
    vi.mocked(startUntilKnown).mockResolvedValue({ kind: 'redirect', url: PAGE_URL, qr: false })
    await render()
    await act(async () => submit())
    await wait(6000)
    expect(container.querySelector(`a[href="${PAGE_URL}"]`)).not.toBeNull()
    const shown = new Event('pageshow')
    Object.defineProperty(shown, 'persisted', { value: true })
    await act(async () => {
      window.dispatchEvent(shown)
    })
    expect(container.querySelector(`a[href="${PAGE_URL}"]`)).toBeNull()
    const submitButton = container.querySelector('button[type="submit"]')
    expect(submitButton?.matches(':disabled')).toBe(false)
  })

  it('keeps one page heading while the list is loading and after it arrives', async () => {
    let answer: (list: ProgramView[]) => void = () => {}
    vi.mocked(loadPrograms).mockReturnValue(
      new Promise<ProgramView[]>((resolve) => {
        answer = resolve
      }) as ReturnType<typeof loadPrograms>,
    )
    await render()
    const headings = () =>
      [...container.querySelectorAll('h1')].filter((h) => h.textContent === 'Оформление')
    expect(headings()).toHaveLength(1)
    await act(async () => {
      answer(programs)
    })
    expect(text()).toContain('Три платежа')
    expect(headings()).toHaveLength(1)
  })

  it.each([
    { device: 'computer with a QR code', desktop: true, qr: true, target: '/installment/result' },
    { device: 'phone with a QR code', desktop: false, qr: true, target: PAGE_URL },
    { device: 'computer without a QR code', desktop: true, qr: false, target: PAGE_URL },
  ])('opens $target for a $device', async ({ desktop, qr, target }) => {
    Object.defineProperty(window, 'matchMedia', {
      configurable: true,
      value: () => ({ matches: desktop }),
    })
    vi.mocked(loadPrograms).mockResolvedValue(programs)
    vi.mocked(startUntilKnown).mockResolvedValue({ kind: 'redirect', url: PAGE_URL, qr })
    await render()
    await act(async () => submit())
    await wait(6000)
    expect(assign).toHaveBeenCalledWith(target)
    expect(container.querySelector(`a[href="${target}"]`)).not.toBeNull()
  })

  it('renders the same heading on the server, before the browser mounts', () => {
    const html = renderToString(createElement(Installment))
    expect(html.split('Оформление').length - 1).toBe(1)
    expect(html).toContain('min-h-96')
  })
})
