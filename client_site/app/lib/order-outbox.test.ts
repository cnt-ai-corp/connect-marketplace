import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'

type Outbox = typeof import('~/lib/order-outbox')

const KEY = 'movlaev-order-outbox'
const REF = 'M-A2B3C4'
const DAY = 24 * 60 * 60 * 1000
const ALPHA = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ'

let outbox: Outbox

function entry(reference = REF, at = Date.now()) {
  return {
    reference,
    messenger: 'whatsapp' as const,
    items: [{ variant_id: 'var_1', quantity: 2 }],
    at,
  }
}

function refFor(index: number): string {
  let code = ''
  for (let k = 0; k < 6; k++) code += ALPHA[Math.floor(index / 26 ** k) % 26]
  return `M-${code}`
}

function memoryStorage(initial: Record<string, string> = {}) {
  const data = new Map(Object.entries(initial))
  return {
    getItem: (key: string) => data.get(key) ?? null,
    setItem: (key: string, value: string) => {
      data.set(key, value)
    },
    raw: () => data.get(KEY) ?? null,
  }
}

function brokenStorage() {
  return {
    getItem: () => {
      throw new Error('blocked')
    },
    setItem: () => {
      throw new Error('blocked')
    },
  }
}

function stored(storage: { raw: () => string | null }): string[] {
  const raw = storage.raw()
  return raw === null ? [] : (JSON.parse(raw) as { reference: string }[]).map((e) => e.reference)
}

function useWindow(localStorage: unknown, extra: Record<string, unknown> = {}) {
  vi.stubGlobal('window', { localStorage, ...extra })
}

function respond(status: number) {
  return vi.fn(async () => new Response(null, { status }))
}

function offline() {
  return vi.fn(async (): Promise<Response> => {
    throw new TypeError('fetch failed')
  })
}

beforeEach(async () => {
  vi.resetModules()
  outbox = await import('~/lib/order-outbox')
})

afterEach(() => {
  vi.unstubAllGlobals()
  vi.useRealTimers()
})

describe('sendEntry', () => {
  it.each([204, 400, 422])('forgets the order after %i', async (status) => {
    const storage = memoryStorage()
    useWindow(storage)
    outbox.rememberOrder(entry())
    await outbox.sendEntry(entry(), respond(status))
    expect(stored(storage)).toEqual([])
  })

  it.each([202, 403, 429, 502])('keeps the order after %i', async (status) => {
    const storage = memoryStorage()
    useWindow(storage)
    outbox.rememberOrder(entry())
    await outbox.sendEntry(entry(), respond(status))
    expect(stored(storage)).toEqual([REF])
  })

  it('keeps the order when the request throws, and never throws itself', async () => {
    const storage = memoryStorage()
    useWindow(storage)
    outbox.rememberOrder(entry())
    await expect(outbox.sendEntry(entry(), offline())).resolves.toBeUndefined()
    expect(stored(storage)).toEqual([REF])
  })

  it('aborts a request that hangs after 20 seconds and keeps the order', async () => {
    vi.useFakeTimers()
    const storage = memoryStorage()
    useWindow(storage)
    outbox.rememberOrder(entry())
    let signal: AbortSignal | null | undefined
    const fetcher = vi.fn(
      (_url: string, init: RequestInit) =>
        new Promise<Response>((_resolve, reject) => {
          signal = init.signal
          init.signal?.addEventListener('abort', () => reject(new TypeError('aborted')))
        }),
    )
    const sending = outbox.sendEntry(entry(), fetcher)
    await vi.advanceTimersByTimeAsync(19_999)
    expect(signal?.aborted).toBe(false)
    await vi.advanceTimersByTimeAsync(1)
    await sending
    expect(signal?.aborted).toBe(true)
    expect(stored(storage)).toEqual([REF])
  })

  it('sends the order when AbortSignal.timeout is missing, as on older Safari and iOS', async () => {
    const storage = memoryStorage()
    useWindow(storage)
    outbox.rememberOrder(entry())
    const original = Reflect.get(AbortSignal, 'timeout')
    Reflect.set(AbortSignal, 'timeout', undefined)
    try {
      const fetcher = respond(204)
      await outbox.sendEntry(entry(), fetcher)
      expect(fetcher).toHaveBeenCalledTimes(1)
      expect(stored(storage)).toEqual([])
    } finally {
      Reflect.set(AbortSignal, 'timeout', original)
    }
  })

  it('sends only the reference, messenger and items, with a timeout and keepalive', async () => {
    useWindow(memoryStorage())
    const fetcher = respond(204)
    await outbox.sendEntry(entry(), fetcher)
    const [url, init] = fetcher.mock.calls[0] as unknown as [string, RequestInit]
    expect(url).toBe('/order')
    expect(init.keepalive).toBe(true)
    expect(init.signal).toBeInstanceOf(AbortSignal)
    expect(JSON.parse(String(init.body))).toEqual({
      reference: REF,
      messenger: 'whatsapp',
      items: [{ variant_id: 'var_1', quantity: 2 }],
    })
  })
})

describe('flushOutbox', () => {
  it('sends an order after an offline attempt, with the same reference, and empties the list', async () => {
    const storage = memoryStorage()
    useWindow(storage)
    outbox.rememberOrder(entry())
    expect(await outbox.flushOutbox(offline())).toBe(1)

    const fetcher = respond(204)
    expect(await outbox.flushOutbox(fetcher)).toBe(0)
    const body = JSON.parse(
      String((fetcher.mock.calls[0] as unknown as [string, RequestInit])[1].body),
    )
    expect(body.reference).toBe(REF)
    expect(stored(storage)).toEqual([])
  })

  it('sends one request per order when two flushes run at the same time', async () => {
    useWindow(memoryStorage())
    outbox.rememberOrder(entry())
    let release: () => void = () => {}
    const gate = new Promise<void>((resolve) => {
      release = resolve
    })
    const fetcher = vi.fn(async () => {
      await gate
      return new Response(null, { status: 204 })
    })

    const first = outbox.flushOutbox(fetcher)
    const second = outbox.flushOutbox(fetcher)
    release()
    await Promise.all([first, second])

    expect(fetcher).toHaveBeenCalledTimes(1)
  })

  it('stores at most 20 orders and drops the oldest first', async () => {
    const storage = memoryStorage()
    useWindow(storage)
    for (let i = 0; i < 21; i++) outbox.rememberOrder(entry(refFor(i)))
    const refs = stored(storage)
    expect(refs).toHaveLength(20)
    expect(refs).not.toContain(refFor(0))
    expect(refs).toContain(refFor(20))
  })

  it('keeps one copy when the same reference is remembered twice', async () => {
    const storage = memoryStorage()
    useWindow(storage)
    outbox.rememberOrder(entry())
    outbox.rememberOrder({ ...entry(), messenger: 'telegram' })
    expect(stored(storage)).toEqual([REF])
    const fetcher = respond(202)
    await outbox.flushOutbox(fetcher)
    const body = JSON.parse(
      String((fetcher.mock.calls[0] as unknown as [string, RequestInit])[1].body),
    )
    expect(body.messenger).toBe('telegram')
  })

  it('does not send an order older than 24 hours', async () => {
    const storage = memoryStorage()
    useWindow(storage)
    outbox.rememberOrder(entry(REF, Date.now() - DAY - 1000))
    const fetcher = respond(204)
    expect(await outbox.flushOutbox(fetcher)).toBe(0)
    expect(fetcher).not.toHaveBeenCalled()
  })

  it('skips broken entries and survives broken JSON', async () => {
    const storage = memoryStorage({ [KEY]: '{"not": "a list"' })
    useWindow(storage)
    expect(await outbox.flushOutbox(respond(204))).toBe(0)

    storage.setItem(
      KEY,
      JSON.stringify([
        { reference: 'bad', messenger: 'whatsapp', items: [], at: Date.now() },
        { ...entry(), items: [{ variant_id: 'var_1', quantity: 100 }] },
        entry(refFor(3)),
      ]),
    )
    const fetcher = respond(204)
    expect(await outbox.flushOutbox(fetcher)).toBe(0)
    expect(fetcher).toHaveBeenCalledTimes(1)
  })

  it('does not send an in-memory order older than 24 hours', async () => {
    useWindow(brokenStorage())
    outbox.rememberOrder(entry(REF, Date.now() - DAY - 1000))
    const fetcher = respond(204)
    expect(await outbox.flushOutbox(fetcher)).toBe(0)
    expect(fetcher).not.toHaveBeenCalled()
  })

  it('keeps working in memory when storage throws', async () => {
    useWindow(brokenStorage())
    outbox.rememberOrder(entry())
    const fetcher = respond(204)
    expect(await outbox.flushOutbox(fetcher)).toBe(0)
    expect(fetcher).toHaveBeenCalledTimes(1)
    const body = JSON.parse(
      String((fetcher.mock.calls[0] as unknown as [string, RequestInit])[1].body),
    )
    expect(body.reference).toBe(REF)
  })
})

describe('watchOutbox', () => {
  function target() {
    const handlers = new Map<string, Set<() => void>>()
    return {
      addEventListener(type: string, fn: () => void) {
        if (!handlers.has(type)) handlers.set(type, new Set())
        handlers.get(type)?.add(fn)
      },
      removeEventListener(type: string, fn: () => void) {
        handlers.get(type)?.delete(fn)
      },
      fire(type: string) {
        for (const fn of handlers.get(type) ?? []) fn()
      },
    }
  }

  it('sends on start and on online, stops after cleanup, and retries every minute', async () => {
    vi.useFakeTimers()
    const win = target()
    const doc = Object.assign(target(), { visibilityState: 'visible' })
    const storage = memoryStorage()
    useWindow(storage, win)
    vi.stubGlobal('document', doc)
    outbox.rememberOrder(entry())

    const fetcher = offline()
    vi.stubGlobal('fetch', fetcher)
    const stop = outbox.watchOutbox()
    await vi.advanceTimersByTimeAsync(0)
    expect(fetcher).toHaveBeenCalledTimes(1)

    win.fire('online')
    await vi.advanceTimersByTimeAsync(0)
    expect(fetcher).toHaveBeenCalledTimes(2)

    await vi.advanceTimersByTimeAsync(60_000)
    expect(fetcher).toHaveBeenCalledTimes(3)

    stop()
    win.fire('online')
    await vi.advanceTimersByTimeAsync(120_000)
    expect(fetcher).toHaveBeenCalledTimes(3)
    expect(stored(storage)).toEqual([REF])
  })

  it('retries an order saved after mount, even when the watcher started on an empty list', async () => {
    vi.useFakeTimers()
    const win = target()
    const doc = Object.assign(target(), { visibilityState: 'visible' })
    useWindow(memoryStorage(), win)
    vi.stubGlobal('document', doc)

    const fetcher = respond(502)
    vi.stubGlobal('fetch', fetcher)
    const stop = outbox.watchOutbox()
    await vi.advanceTimersByTimeAsync(0)
    expect(fetcher).not.toHaveBeenCalled()

    outbox.rememberOrder(entry())
    await outbox.sendEntry(entry(), respond(502))
    expect(fetcher).not.toHaveBeenCalled()

    await vi.advanceTimersByTimeAsync(60_000)
    expect(fetcher).toHaveBeenCalledTimes(1)
    await vi.advanceTimersByTimeAsync(60_000)
    expect(fetcher).toHaveBeenCalledTimes(2)
    const body = JSON.parse(
      String((fetcher.mock.calls[0] as unknown as [string, RequestInit])[1].body),
    )
    expect(body.reference).toBe(REF)
    stop()
  })

  it('retries when the tab becomes visible, but not when it is hidden', async () => {
    const win = target()
    const doc = Object.assign(target(), { visibilityState: 'hidden' })
    useWindow(memoryStorage(), win)
    vi.stubGlobal('document', doc)
    outbox.rememberOrder(entry())
    const fetcher = offline()
    vi.stubGlobal('fetch', fetcher)

    const stop = outbox.watchOutbox()
    // Let the first attempt finish, so the next event starts a new one instead of joining it.
    await new Promise((resolve) => setTimeout(resolve, 10))
    expect(fetcher).toHaveBeenCalledTimes(1)
    doc.fire('visibilitychange')
    await new Promise((resolve) => setTimeout(resolve, 10))
    expect(fetcher).toHaveBeenCalledTimes(1)

    doc.visibilityState = 'visible'
    doc.fire('visibilitychange')
    await new Promise((resolve) => setTimeout(resolve, 10))
    expect(fetcher).toHaveBeenCalledTimes(2)
    stop()
  })
})
