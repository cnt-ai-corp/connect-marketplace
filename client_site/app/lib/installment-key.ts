const KEY = 'movlaev-installment-attempt'

interface Attempt {
  key: string
  composition: string
}

type Storage = Pick<globalThis.Storage, 'getItem' | 'setItem' | 'removeItem'>

function isAttempt(value: unknown): value is Attempt {
  if (typeof value !== 'object' || value === null) return false
  const attempt = value as Record<string, unknown>
  return typeof attempt.key === 'string' && typeof attempt.composition === 'string'
}

// One key per purchase attempt: the same cart reuses it, so a repeated tap cannot open a second operation.
// A changed cart gets a new key. Storage that is blocked falls back to a new key on each call.
export function attemptKey(composition: string, storage: Storage = window.sessionStorage): string {
  try {
    const parsed: unknown = JSON.parse(storage.getItem(KEY) ?? 'null')
    if (isAttempt(parsed) && parsed.composition === composition) return parsed.key
  } catch {
    // Broken or blocked storage: a new key is made below.
  }
  const key = crypto.randomUUID()
  try {
    storage.setItem(KEY, JSON.stringify({ key, composition }))
  } catch {
    // Storage can be full or blocked; the key then lasts for this call only.
  }
  return key
}

// Called once the purchase is finished or refused: a new attempt needs a new key.
export function forgetAttempt(storage: Storage = window.sessionStorage): void {
  try {
    storage.removeItem(KEY)
  } catch {
    // Nothing to forget when storage is blocked.
  }
}
