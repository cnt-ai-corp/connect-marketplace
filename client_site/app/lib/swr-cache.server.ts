export interface SwrCacheOptions<T> {
  load: () => Promise<T>
  freshMs: number
  retryMs: number
  now?: () => number
}

// Serves a fresh value at once. A stale value is served at once too, while one background load refreshes it.
export function createSwrCache<T>({
  load,
  freshMs,
  retryMs,
  now = () => Date.now(),
}: SwrCacheOptions<T>) {
  let current: { value: T; at: number } | null = null
  let inFlight: Promise<T> | null = null
  let retryAt = 0

  function start(): Promise<T> {
    const promise = (async () => load())().then(
      (value) => {
        current = { value, at: now() }
        inFlight = null
        return value
      },
      (error: unknown) => {
        inFlight = null
        throw error
      },
    )
    inFlight = promise
    return promise
  }

  return {
    get(): Promise<T> {
      if (current && now() - current.at < freshMs) return Promise.resolve(current.value)
      if (!current) return inFlight ?? start()
      if (!inFlight && now() >= retryAt) {
        start().catch((error: unknown) => {
          retryAt = now() + retryMs
          console.error('Background refresh failed; the last good value is still served', error)
        })
      }
      return Promise.resolve(current.value)
    },
  }
}
