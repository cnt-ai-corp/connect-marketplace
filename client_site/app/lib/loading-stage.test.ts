import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import { installmentAvailable } from '~/lib/installment.server'
import { stageAt } from '~/lib/loading-stage'
import { loader } from '~/routes/cart'

vi.mock('~/lib/installment.server', async (importOriginal) => ({
  ...(await importOriginal<typeof import('~/lib/installment.server')>()),
  installmentAvailable: vi.fn(),
}))

const PREVIEW = 'p'.repeat(24)

function get(cookie?: string) {
  const request = new Request('https://movlaev.test/cart', { headers: cookie ? { cookie } : {} })
  return { request, params: {}, context: {} } as unknown as Parameters<typeof loader>[0]
}

describe('stageAt', () => {
  it.each([
    [0, 'quiet'],
    [999, 'quiet'],
    [1000, 'skeleton'],
    [5999, 'skeleton'],
    [6000, 'slow'],
  ])('%i ms is %s', (elapsedMs, stage) => {
    expect(stageAt(elapsedMs)).toBe(stage)
  })
})

describe('cart loader waits for the installment check at most 1500 ms', () => {
  beforeEach(() => {
    vi.useFakeTimers()
  })

  afterEach(() => {
    vi.useRealTimers()
    vi.mocked(installmentAvailable).mockReset()
  })

  it('answers with no installment when the check hangs', async () => {
    vi.mocked(installmentAvailable).mockReturnValue(new Promise<boolean>(() => {}))
    const pending = loader(get())
    await vi.advanceTimersByTimeAsync(1500)
    await expect(pending).resolves.toEqual({ installment: false })
    expect(vi.getTimerCount()).toBe(0)
  })

  it('keeps the no-store header for a test buyer page when the check hangs', async () => {
    vi.mocked(installmentAvailable).mockReturnValue(new Promise<boolean>(() => {}))
    const pending = loader(get(`installment_preview=${PREVIEW}`))
    await vi.advanceTimersByTimeAsync(1500)
    const result = (await pending) as unknown as {
      data: { installment: boolean }
      init: { headers: Record<string, string> }
    }
    expect(result.data).toEqual({ installment: false })
    expect(result.init.headers).toEqual({ 'Cache-Control': 'private, no-store' })
  })

  it('uses a quick answer and clears its timer', async () => {
    vi.mocked(installmentAvailable).mockResolvedValue(true)
    await expect(loader(get())).resolves.toEqual({ installment: true })
    expect(vi.getTimerCount()).toBe(0)
  })
})
