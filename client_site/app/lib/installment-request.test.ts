import { afterEach, describe, expect, it, vi } from 'vitest'
import { type Fetcher, loadPrograms, startOnce, startUntilKnown } from '~/lib/installment-request'

const BODY = JSON.stringify({ key: '1b9d6bcd-bbfd-4b2d-9b5d-ab8dfbbd4bed', items: [] })
const REDIRECT = 'https://gateway.test/pay/abc'

function reply(status: number, body: unknown = {}): Response {
  return new Response(typeof body === 'string' ? body : JSON.stringify(body), {
    status,
    headers: { 'content-type': 'application/json' },
  })
}

function fetcherOf(...answers: Array<() => Response | Promise<Response>>) {
  const mock = vi.fn(async () => {
    const next = answers.length > 1 ? answers.shift() : answers[0]
    return (next as () => Response | Promise<Response>)()
  })
  return { mock, fetcher: mock as unknown as Fetcher }
}

const ok = () => reply(200, { redirectUrl: REDIRECT })

afterEach(() => {
  vi.useRealTimers()
  vi.restoreAllMocks()
})

describe('startOnce', () => {
  it('is a redirect for a 200 with an https address', async () => {
    const { fetcher } = fetcherOf(ok)
    expect(await startOnce(BODY, fetcher)).toEqual({ kind: 'redirect', url: REDIRECT, qr: false })
  })

  it.each([
    ['an http address', () => reply(200, { redirectUrl: 'http://gateway.test/pay' })],
    ['no address', () => reply(200, {})],
    ['a body that is not JSON', () => reply(200, 'not json')],
    ['a 202', () => reply(202, { error: 'pending' })],
    ['a 429', () => reply(429)],
    ['a 502', () => reply(502)],
    ['a 503', () => reply(503)],
  ])('is unknown for %s', async (_, answer) => {
    const { fetcher } = fetcherOf(answer)
    expect(await startOnce(BODY, fetcher)).toEqual({ kind: 'unknown' })
  })

  it('is unknown when the connection breaks', async () => {
    const { fetcher } = fetcherOf(() => {
      throw new TypeError('fetch failed')
    })
    expect(await startOnce(BODY, fetcher)).toEqual({ kind: 'unknown' })
  })

  it.each([400, 403, 422] as const)('is refused for a %i', async (status) => {
    const { fetcher } = fetcherOf(() => reply(status))
    expect(await startOnce(BODY, fetcher)).toEqual({ kind: 'refused', status })
  })

  it('is a redirect to the result page for a 200 with exactly that path', async () => {
    const { fetcher } = fetcherOf(() => reply(200, { redirectUrl: '/installment/result' }))
    expect(await startOnce(BODY, fetcher)).toEqual({
      kind: 'redirect',
      url: '/installment/result',
      qr: false,
    })
  })

  it.each(['/other', '//evil.example', '/installment/result/extra'])(
    'is unknown for the relative address %s',
    async (address) => {
      const { fetcher } = fetcherOf(() => reply(200, { redirectUrl: address }))
      expect(await startOnce(BODY, fetcher)).toEqual({ kind: 'unknown' })
    },
  )
})

describe('startUntilKnown', () => {
  it('repeats the same body after a 202 and ends with the redirect, pausing 10 seconds', async () => {
    vi.useFakeTimers()
    const { mock, fetcher } = fetcherOf(() => reply(202), ok)
    const onUnknown = vi.fn()
    const pending = startUntilKnown(BODY, {
      onUnknown,
      signal: new AbortController().signal,
      fetcher,
    })
    await vi.advanceTimersByTimeAsync(9_999)
    expect(mock).toHaveBeenCalledTimes(1)
    await vi.advanceTimersByTimeAsync(1)
    expect(await pending).toEqual({ kind: 'redirect', url: REDIRECT, qr: false })
    expect(mock).toHaveBeenCalledTimes(2)
    expect(onUnknown).toHaveBeenCalledTimes(1)
    const [first, second] = mock.mock.calls as unknown as Array<[string, RequestInit]>
    expect(second[1].body).toBe(first[1].body)
    expect(first[1].body).toBe(BODY)
  })

  it('gives up with unknown after at most 12 calls when every answer is a 503', async () => {
    vi.useFakeTimers()
    const { mock, fetcher } = fetcherOf(() => reply(503))
    const pending = startUntilKnown(BODY, {
      onUnknown: () => {},
      signal: new AbortController().signal,
      fetcher,
    })
    await vi.advanceTimersByTimeAsync(10 * 60 * 1000)
    expect(await pending).toEqual({ kind: 'unknown' })
    expect(mock.mock.calls.length).toBeLessThanOrEqual(12)
    expect(mock).toHaveBeenCalledTimes(12)
  })

  it('ends with the refusal when a 422 comes after a 503', async () => {
    vi.useFakeTimers()
    const { mock, fetcher } = fetcherOf(
      () => reply(503),
      () => reply(422),
    )
    const pending = startUntilKnown(BODY, {
      onUnknown: () => {},
      signal: new AbortController().signal,
      fetcher,
    })
    await vi.advanceTimersByTimeAsync(10_000)
    expect(await pending).toEqual({ kind: 'refused', status: 422 })
    expect(mock).toHaveBeenCalledTimes(2)
  })

  it('makes no new call once the page is left during the pause', async () => {
    vi.useFakeTimers()
    const { mock, fetcher } = fetcherOf(() => reply(503))
    const controller = new AbortController()
    const onUnknown = vi.fn()
    const pending = startUntilKnown(BODY, { onUnknown, signal: controller.signal, fetcher })
    await vi.advanceTimersByTimeAsync(0)
    expect(mock).toHaveBeenCalledTimes(1)
    expect(onUnknown).toHaveBeenCalledTimes(1)
    controller.abort()
    expect(await pending).toEqual({ kind: 'unknown' })
    await vi.advanceTimersByTimeAsync(60_000)
    expect(mock).toHaveBeenCalledTimes(1)
  })
})

describe('loadPrograms', () => {
  const ITEMS = [{ variant_id: 'var_1', quantity: 1 }]

  it.each([
    ['a 503', () => reply(503)],
    ['a connection error', () => Promise.reject(new TypeError('fetch failed'))],
    ['an answer without a list', () => reply(200, { programs: 'none' })],
  ])('is null for %s', async (_, answer) => {
    const mock = vi.fn(answer)
    expect(await loadPrograms(ITEMS, mock as unknown as Fetcher)).toBeNull()
  })

  it('is an empty list when the marketplace has no programmes', async () => {
    const mock = vi.fn(async () => reply(200, { programs: [] }))
    expect(await loadPrograms(ITEMS, mock as unknown as Fetcher)).toEqual([])
  })
})

// A request that never answers, and fails only when its signal is aborted, as a browser request does.
const hang: Fetcher = (_input, init) =>
  new Promise((_, reject) => {
    init?.signal?.addEventListener('abort', () => reject(new DOMException('aborted', 'AbortError')))
  })

describe('startUntilKnown with another tab', () => {
  it('stops with superseded during the pause when another tab replaced the key', async () => {
    vi.useFakeTimers()
    let current = true
    const { mock, fetcher } = fetcherOf(() => reply(503), ok)
    const pending = startUntilKnown(BODY, {
      onUnknown: () => {},
      signal: new AbortController().signal,
      fetcher,
      isCurrent: () => current,
    })
    await vi.advanceTimersByTimeAsync(0)
    current = false
    await vi.advanceTimersByTimeAsync(10_000)
    expect(await pending).toEqual({ kind: 'superseded' })
    expect(mock).toHaveBeenCalledTimes(1)
  })

  it('sends nothing when the key is already replaced before the first send', async () => {
    const { mock, fetcher } = fetcherOf(ok)
    const outcome = await startUntilKnown(BODY, {
      onUnknown: () => {},
      signal: new AbortController().signal,
      fetcher,
      isCurrent: () => false,
    })
    expect(outcome).toEqual({ kind: 'superseded' })
    expect(mock).not.toHaveBeenCalled()
  })
})

describe('request timeouts without AbortSignal.timeout', () => {
  it('does not call AbortSignal.timeout, which older Safari lacks', async () => {
    const spy = vi.spyOn(AbortSignal, 'timeout')
    await loadPrograms([{ variant_id: 'var_1', quantity: 1 }], (async () =>
      reply(200, { programs: [] })) as unknown as Fetcher)
    expect(await startOnce(BODY, (async () => ok()) as unknown as Fetcher)).toEqual({
      kind: 'redirect',
      url: REDIRECT,
      qr: false,
    })
    expect(spy).not.toHaveBeenCalled()
  })

  it('gives null for a programs request that never answers, after 15 seconds', async () => {
    vi.useFakeTimers()
    const pending = loadPrograms([{ variant_id: 'var_1', quantity: 1 }], hang)
    await vi.advanceTimersByTimeAsync(14_999)
    let settled = false
    void pending.then(() => {
      settled = true
    })
    await vi.advanceTimersByTimeAsync(0)
    expect(settled).toBe(false)
    await vi.advanceTimersByTimeAsync(1)
    expect(await pending).toBeNull()
  })

  it('gives unknown for a start request that never answers, after 20 seconds', async () => {
    vi.useFakeTimers()
    const pending = startOnce(BODY, hang)
    await vi.advanceTimersByTimeAsync(20_000)
    expect(await pending).toEqual({ kind: 'unknown' })
  })
})
