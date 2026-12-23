const KEY = 'movlaev-installment-attempt'
const WINDOW_MS = 30 * 60 * 1000
const MAX_REPLACES = 10

export interface Attempt {
  key: string
  composition: string
  at: number
  replaces: string[]
  // Set once the marketplace has opened the contract: only such a record may be forgotten.
  opened?: boolean
}

type Storage = Pick<globalThis.Storage, 'getItem' | 'setItem' | 'removeItem'>

// The last attempt, kept in memory for a browser whose storage throws or cannot be written.
let memory: Attempt | null = null
// True after a write failed: the storage then holds an older record, so memory is read instead.
let unsaved = false

function isAttempt(value: unknown): value is Attempt {
  if (typeof value !== 'object' || value === null) return false
  const attempt = value as Record<string, unknown>
  return (
    typeof attempt.key === 'string' &&
    typeof attempt.composition === 'string' &&
    typeof attempt.at === 'number' &&
    Array.isArray(attempt.replaces) &&
    attempt.replaces.every((item) => typeof item === 'string')
  )
}

// An older record has no `at` or `replaces`: it cannot be reused, but its key is still reported as replaced.
function legacyKey(value: unknown): string | null {
  if (typeof value !== 'object' || value === null) return null
  const key = (value as Record<string, unknown>).key
  return typeof key === 'string' ? key : null
}

function resolveStorage(storage?: Storage): Storage | null {
  if (storage) return storage
  try {
    return window.localStorage ?? null
  } catch {
    return null
  }
}

// A broken record counts as no record.
function parse(raw: string | null): unknown {
  if (raw === null) return null
  try {
    return JSON.parse(raw)
  } catch {
    return null
  }
}

function recordFor(target: Storage | null): {
  attempt: Attempt | null
  legacy: string | null
} {
  if (unsaved || !target) return { attempt: memory, legacy: null }
  let value: unknown
  try {
    value = parse(target.getItem(KEY))
  } catch {
    return { attempt: memory, legacy: null }
  }
  if (isAttempt(value)) return { attempt: value, legacy: null }
  return { attempt: null, legacy: legacyKey(value) }
}

function save(target: Storage | null, attempt: Attempt): void {
  memory = attempt
  try {
    target?.setItem(KEY, JSON.stringify(attempt))
    unsaved = false
  } catch {
    // Storage can be full or blocked: the record then lives in memory until a write succeeds.
    unsaved = true
  }
}

// Keeps the last occurrence of each key, and at most the last ten.
function recent(keys: string[]): string[] {
  return keys.filter((key, index) => keys.lastIndexOf(key) === index).slice(-MAX_REPLACES)
}

// One purchase attempt for all tabs of this browser. The same cart within 30 minutes reuses its key, so a repeated tap
// or a second tab cannot open a second contract. A changed cart gets a new key, and the keys it replaces are sent along:
// the marketplace closes them before it opens the new one.
export function currentAttempt(
  composition: string,
  storage?: Storage,
  now = Date.now(),
): { key: string; replaces: string[] } {
  const target = resolveStorage(storage)
  const { attempt, legacy } = recordFor(target)
  if (attempt && attempt.composition === composition && now - attempt.at < WINDOW_MS) {
    return { key: attempt.key, replaces: [...attempt.replaces] }
  }
  const carried = attempt ? [...attempt.replaces, attempt.key] : legacy ? [legacy] : []
  const next: Attempt = {
    key: crypto.randomUUID(),
    composition,
    at: now,
    replaces: recent(carried),
  }
  save(target, next)
  return { key: next.key, replaces: [...next.replaces] }
}

// Called once the marketplace has answered with a contract. The replaced keys stay: the answer may be an earlier
// contract, which only they lead to. The marketplace skips the keys that are already closed.
export function settleAttempt(key: string, storage?: Storage): void {
  const target = resolveStorage(storage)
  const { attempt } = recordFor(target)
  if (!attempt || attempt.key !== key) return
  save(target, { ...attempt, opened: true })
}

// True while the stored purchase still has this key. A page that finds another key stops sending its old one.
// Without any record (storage blocked and nothing in memory) the key is taken as current.
export function isCurrentAttempt(key: string, storage?: Storage): boolean {
  const { attempt } = recordFor(resolveStorage(storage))
  return !attempt || attempt.key === key
}

// Called once the purchase is finished or refused: a new attempt needs a new key. A record that is not opened yet
// belongs to a newer purchase in another tab, so it stays.
export function forgetAttempt(storage?: Storage): void {
  const target = resolveStorage(storage)
  const { attempt } = recordFor(target)
  if (attempt && !attempt.opened) return
  memory = null
  unsaved = false
  try {
    target?.removeItem(KEY)
  } catch {
    // Nothing to forget when storage is blocked.
  }
}
