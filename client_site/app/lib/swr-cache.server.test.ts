import { afterEach, describe, expect, it, vi } from 'vitest'
import { createSwrCache } from '~/lib/swr-cache.server'

// A cache whose clock the test moves by hand: tick(ms) moves it forward.
function clockCache<T>(load: () => Promise<T>) {
  let clock = 0
  const cache = createSwrCache({ load, freshMs: 30_000, retryMs: 10_000, now: () => clock })
  return {
    cache,
    tick: (ms: number) => {
      clock += ms
    },
  }
}

describe('createSwrCache', () => {
  afterEach(() => {
    vi.restoreAllMocks()
  })

  it('runs one load for ten calls at the same time', async () => {
    const load = vi.fn(() => new Promise<number>((resolve) => setTimeout(() => resolve(1), 5)))
    const { cache } = clockCache(load)
    const results = await Promise.all(Array.from({ length: 10 }, () => cache.get()))
    expect(results).toEqual(Array(10).fill(1))
    expect(load).toHaveBeenCalledTimes(1)
  })

  it('returns a fresh value without a new load', async () => {
    const load = vi.fn(async () => 'v1')
    const { cache, tick } = clockCache(load)
    expect(await cache.get()).toBe('v1')
    tick(29_000)
    expect(await cache.get()).toBe('v1')
    expect(load).toHaveBeenCalledTimes(1)
  })

  it('serves a stale value at once and refreshes it in the background, once', async () => {
    let version = 1
    const load = vi.fn(async () => version)
    const { cache, tick } = clockCache(load)
    expect(await cache.get()).toBe(1)

    version = 2
    tick(30_000)
    expect(await cache.get()).toBe(1)
    expect(await cache.get()).toBe(1)
    await vi.waitFor(async () => expect(await cache.get()).toBe(2))
    expect(load).toHaveBeenCalledTimes(2)
  })

  it('keeps the old value when a background load fails, and waits retryMs before the next try', async () => {
    const errorLog = vi.spyOn(console, 'error').mockImplementation(() => {})
    let fail = false
    const load = vi.fn(async () => {
      if (fail) throw new Error('api down')
      return 'old'
    })
    const { cache, tick } = clockCache(load)
    expect(await cache.get()).toBe('old')

    fail = true
    tick(30_000)
    expect(await cache.get()).toBe('old')
    await vi.waitFor(() => expect(errorLog).toHaveBeenCalledTimes(1))
    expect(await cache.get()).toBe('old')
    expect(load).toHaveBeenCalledTimes(2)

    tick(9_000)
    expect(await cache.get()).toBe('old')
    expect(load).toHaveBeenCalledTimes(2)

    tick(1_000)
    expect(await cache.get()).toBe('old')
    expect(load).toHaveBeenCalledTimes(3)
    await vi.waitFor(() => expect(errorLog).toHaveBeenCalledTimes(2))
  })

  it('passes the error to the caller when the first load fails, and the next call tries again', async () => {
    let fail = true
    const load = vi.fn(async () => {
      if (fail) throw new Error('api down')
      return 'ok'
    })
    const { cache } = clockCache(load)
    await expect(cache.get()).rejects.toThrow('api down')
    fail = false
    expect(await cache.get()).toBe('ok')
    expect(load).toHaveBeenCalledTimes(2)
  })
})
