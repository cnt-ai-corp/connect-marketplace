import { timeoutSignal } from '~/lib/timeout-signal'

export interface OutboxEntry {
  reference: string
  messenger: 'whatsapp' | 'telegram'
  items: { variant_id: string; quantity: number }[]
  at: number
}

type Fetcher = (input: string, init: RequestInit) => Promise<Response>

const KEY = 'movlaev-order-outbox'
const MAX_ENTRIES = 20
const MAX_AGE_MS = 24 * 60 * 60 * 1000
const RETRY_MS = 60_000
const REQUEST_TIMEOUT_MS = 20_000
const REFERENCE = /^M-[2-9A-Z]{6}$/
const MAX_QUANTITY = 99

// Used when localStorage is blocked or full: the list then lives as long as the tab.
let memory: OutboxEntry[] | null = null
let inFlight: Promise<number> | null = null

function isEntry(value: unknown): value is OutboxEntry {
  if (typeof value !== 'object' || value === null) return false
  const entry = value as Record<string, unknown>
  if (typeof entry.reference !== 'string' || !REFERENCE.test(entry.reference)) return false
  if (entry.messenger !== 'whatsapp' && entry.messenger !== 'telegram') return false
  if (typeof entry.at !== 'number' || !Number.isFinite(entry.at)) return false
  if (!Array.isArray(entry.items) || entry.items.length === 0) return false
  return entry.items.every((item: unknown) => {
    if (typeof item !== 'object' || item === null) return false
    const line = item as Record<string, unknown>
    return (
      typeof line.variant_id === 'string' &&
      line.variant_id.length > 0 &&
      Number.isInteger(line.quantity) &&
      (line.quantity as number) >= 1 &&
      (line.quantity as number) <= MAX_QUANTITY
    )
  })
}

function parse(raw: string | null, now: number): OutboxEntry[] {
  if (raw === null) return []
  let data: unknown
  try {
    data = JSON.parse(raw)
  } catch {
    return []
  }
  if (!Array.isArray(data)) return []
  return data.filter((entry): entry is OutboxEntry => isEntry(entry) && now - entry.at < MAX_AGE_MS)
}

function load(): OutboxEntry[] {
  if (memory) return memory.filter((entry) => Date.now() - entry.at < MAX_AGE_MS)
  try {
    return parse(window.localStorage.getItem(KEY), Date.now())
  } catch {
    return []
  }
}

function save(entries: OutboxEntry[]) {
  try {
    window.localStorage.setItem(KEY, JSON.stringify(entries))
    memory = null
  } catch {
    memory = entries
  }
}

// Keeps the newest entries: the same reference replaces its older copy, and the oldest go first.
export function rememberOrder(entry: OutboxEntry) {
  const kept = load().filter((stored) => stored.reference !== entry.reference)
  kept.push(entry)
  save(kept.slice(-MAX_ENTRIES))
}

export function forgetOrder(reference: string) {
  save(load().filter((stored) => stored.reference !== reference))
}

// Sends one order. Resolves to nothing and never throws; the entry stays unless the marketplace answered for good.
export async function sendEntry(entry: OutboxEntry, fetcher: Fetcher = fetch): Promise<void> {
  const timeout = timeoutSignal(REQUEST_TIMEOUT_MS)
  try {
    const response = await fetcher('/order', {
      method: 'POST',
      keepalive: true,
      headers: { 'content-type': 'application/json' },
      body: JSON.stringify({
        reference: entry.reference,
        messenger: entry.messenger,
        items: entry.items,
      }),
      signal: timeout.signal,
    })
    if ([204, 400, 422].includes(response.status)) forgetOrder(entry.reference)
  } catch {
    // No connection: the entry waits for the next attempt.
  } finally {
    timeout.clear()
  }
}

// Sends the stored orders one after another and returns how many are still waiting.
export function flushOutbox(fetcher: Fetcher = fetch): Promise<number> {
  if (inFlight) return inFlight
  inFlight = (async () => {
    for (const entry of load()) {
      await sendEntry(entry, fetcher)
    }
    return load().length
  })().finally(() => {
    inFlight = null
  })
  return inFlight
}

// Tries again on connection, on return to the tab and every minute. The timer runs even when the list is
// empty, so an order saved after mount is retried too; an empty flush sends no requests.
export function watchOutbox(): () => void {
  function run() {
    void flushOutbox()
  }

  function onVisibility() {
    if (document.visibilityState === 'visible') run()
  }

  const timer = setInterval(run, RETRY_MS)
  window.addEventListener('online', run)
  document.addEventListener('visibilitychange', onVisibility)
  run()

  return () => {
    clearInterval(timer)
    window.removeEventListener('online', run)
    document.removeEventListener('visibilitychange', onVisibility)
  }
}
