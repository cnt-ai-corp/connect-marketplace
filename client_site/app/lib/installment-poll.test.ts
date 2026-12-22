import { describe, expect, it, vi } from 'vitest'
import { nextPollDelay, readStatus } from '~/lib/installment-poll'
import type { Fetcher } from '~/lib/installment-request'

function reply(status: number, body: unknown = {}): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { 'content-type': 'application/json' },
  })
}

describe('nextPollDelay', () => {
  it.each([
    [0, 5_000],
    [119_999, 5_000],
    [120_000, 15_000],
    [599_999, 15_000],
    [600_000, null],
  ])('is the delay for %i ms elapsed', (elapsed, delay) => {
    expect(nextPollDelay(elapsed)).toBe(delay)
  })
})

describe('readStatus', () => {
  it('is the view for a 200', async () => {
    const view = { status: 'waiting', order_number: null }
    const fetcher = vi.fn(async () => reply(200, view))
    expect(await readStatus(fetcher as unknown as Fetcher)).toEqual({ kind: 'view', view })
  })

  it('is no purchase for a 404', async () => {
    const fetcher = vi.fn(async () => reply(404))
    expect(await readStatus(fetcher as unknown as Fetcher)).toEqual({ kind: 'view', view: null })
  })

  it('is failed for a 503', async () => {
    const fetcher = vi.fn(async () => reply(503))
    expect(await readStatus(fetcher as unknown as Fetcher)).toEqual({ kind: 'failed' })
  })

  it('is failed when the connection breaks', async () => {
    const fetcher = vi.fn(async () => {
      throw new TypeError('fetch failed')
    })
    expect(await readStatus(fetcher as unknown as Fetcher)).toEqual({ kind: 'failed' })
  })

  it('is failed for a request that never answers, after 15 seconds', async () => {
    vi.useFakeTimers()
    const hang: Fetcher = (_input, init) =>
      new Promise((_, reject) => {
        init?.signal?.addEventListener('abort', () =>
          reject(new DOMException('aborted', 'AbortError')),
        )
      })
    const pending = readStatus(hang)
    await vi.advanceTimersByTimeAsync(15_000)
    expect(await pending).toEqual({ kind: 'failed' })
    vi.useRealTimers()
  })
})
