import { beforeEach, describe, expect, it } from 'vitest'
import {
  currentAttempt,
  forgetAttempt,
  isCurrentAttempt,
  settleAttempt,
} from '~/lib/installment-key'

const MINUTE = 60 * 1000
const UUID = /^[0-9a-f-]{36}$/

function memoryStorage() {
  const items = new Map<string, string>()
  return {
    getItem: (key: string) => items.get(key) ?? null,
    setItem: (key: string, value: string) => void items.set(key, value),
    removeItem: (key: string) => void items.delete(key),
  }
}

const BLOCKED = {
  getItem: () => {
    throw new Error('blocked')
  },
  setItem: () => {
    throw new Error('blocked')
  },
  removeItem: () => {
    throw new Error('blocked')
  },
}

// The module keeps a record in memory for blocked storage: each test starts from none.
beforeEach(() => {
  forgetAttempt(memoryStorage())
  forgetAttempt(BLOCKED)
})

describe('currentAttempt', () => {
  it('gives two tabs of one browser the same key', () => {
    const storage = memoryStorage()
    const first = currentAttempt('var_1:2', storage)
    const second = currentAttempt('var_1:2', storage)
    expect(second.key).toBe(first.key)
    expect(first.key).toMatch(UUID)
  })

  it('gives a closed and reopened tab the same key', () => {
    const storage = memoryStorage()
    const first = currentAttempt('var_1:2', storage)
    expect(currentAttempt('var_1:2', storage).key).toBe(first.key)
  })

  it('makes a new key when the cart changes and names the old key in replaces', () => {
    const storage = memoryStorage()
    const first = currentAttempt('var_1:2', storage)
    const changed = currentAttempt('var_1:3', storage)
    expect(changed.key).not.toBe(first.key)
    expect(changed.replaces).toEqual([first.key])
  })

  it('makes a new key when the programme changes, with the same lines', () => {
    const storage = memoryStorage()
    const bnpl = currentAttempt('var_1:2|bnpl', storage)
    const murabaha = currentAttempt('var_1:2|murabaha', storage)
    expect(murabaha.key).not.toBe(bnpl.key)
    expect(murabaha.replaces).toEqual([bnpl.key])
  })

  it('keeps every key of two changes in a row until settled', () => {
    const storage = memoryStorage()
    const first = currentAttempt('var_1:2', storage)
    const second = currentAttempt('var_1:3', storage)
    const third = currentAttempt('var_1:4', storage)
    expect(third.replaces).toEqual([first.key, second.key])
  })

  it('keeps the replaced keys after the attempt is settled', () => {
    const storage = memoryStorage()
    const first = currentAttempt('var_1:2', storage)
    const changed = currentAttempt('var_1:3', storage)
    expect(changed.replaces).toEqual([first.key])
    settleAttempt(changed.key, storage)
    const after = currentAttempt('var_1:3', storage)
    expect(after.key).toBe(changed.key)
    expect(after.replaces).toEqual([first.key])
  })

  it('returns the settled key with the replaced key when the same cart is asked again', () => {
    const storage = memoryStorage()
    const start = 1_000_000
    const first = currentAttempt('var_1:2', storage, start)
    const taken = currentAttempt('var_1:2', storage, start + 30 * MINUTE)
    expect(taken.key).not.toBe(first.key)
    expect(taken.replaces).toEqual([first.key])
    settleAttempt(taken.key, storage)
    const again = currentAttempt('var_1:2', storage, start + 30 * MINUTE)
    expect(again.key).toBe(taken.key)
    expect(again.replaces).toEqual([first.key])
  })

  it('makes a new key after 30 minutes and names the old key in replaces', () => {
    const storage = memoryStorage()
    const start = 1_000_000
    const first = currentAttempt('var_1:2', storage, start)
    expect(currentAttempt('var_1:2', storage, start + 29 * MINUTE).key).toBe(first.key)
    const later = currentAttempt('var_1:2', storage, start + 30 * MINUTE)
    expect(later.key).not.toBe(first.key)
    expect(later.replaces).toEqual([first.key])
  })

  it('names the key of an older record without a time in replaces', () => {
    const storage = memoryStorage()
    storage.setItem(
      'movlaev-installment-attempt',
      JSON.stringify({ key: 'old-key-1234567890', composition: 'var_1:2' }),
    )
    const attempt = currentAttempt('var_1:2', storage)
    expect(attempt.key).not.toBe('old-key-1234567890')
    expect(attempt.replaces).toEqual(['old-key-1234567890'])
  })

  it('treats a broken record as no record', () => {
    const storage = memoryStorage()
    storage.setItem('movlaev-installment-attempt', '{not json')
    expect(currentAttempt('var_1:2', storage).replaces).toEqual([])
  })

  it('keeps at most the last ten replaced keys', () => {
    const storage = memoryStorage()
    const keys: string[] = []
    for (let count = 1; count <= 12; count += 1) {
      keys.push(currentAttempt(`var_1:${count}`, storage).key)
    }
    const last = currentAttempt('var_1:99', storage)
    expect(last.replaces).toEqual(keys.slice(-10))
  })

  it('keeps the key in memory when storage throws', () => {
    const first = currentAttempt('var_1:2', BLOCKED)
    expect(first.key).toMatch(UUID)
    expect(currentAttempt('var_1:2', BLOCKED).key).toBe(first.key)
  })

  it('keeps the key in memory when storage cannot be written', () => {
    const storage = memoryStorage()
    const readOnly = {
      ...storage,
      setItem: () => {
        throw new Error('quota')
      },
    }
    const first = currentAttempt('var_1:2', readOnly)
    expect(currentAttempt('var_1:2', readOnly).key).toBe(first.key)
  })

  it('makes a new key after an opened attempt is forgotten, with no replaces', () => {
    const storage = memoryStorage()
    const first = currentAttempt('var_1:2', storage)
    settleAttempt(first.key, storage)
    forgetAttempt(storage)
    const next = currentAttempt('var_1:2', storage)
    expect(next.key).not.toBe(first.key)
    expect(next.replaces).toEqual([])
  })

  it('keeps an attempt that was not opened yet when an older purchase is forgotten', () => {
    const storage = memoryStorage()
    const opened = currentAttempt('var_1:2', storage)
    settleAttempt(opened.key, storage)
    const pending = currentAttempt('var_1:3', storage)
    forgetAttempt(storage)
    expect(isCurrentAttempt(pending.key, storage)).toBe(true)
    const changed = currentAttempt('var_1:4', storage)
    expect(changed.replaces).toEqual([opened.key, pending.key])
  })

  it('does not forget an unopened attempt kept in memory when storage throws', () => {
    const pending = currentAttempt('var_1:3', BLOCKED)
    forgetAttempt(BLOCKED)
    expect(currentAttempt('var_1:3', BLOCKED).key).toBe(pending.key)
  })

  it('reports the stored key as current and any other key as superseded', () => {
    const storage = memoryStorage()
    const first = currentAttempt('var_1:2', storage)
    expect(isCurrentAttempt(first.key, storage)).toBe(true)
    const second = currentAttempt('var_1:3', storage)
    expect(isCurrentAttempt(first.key, storage)).toBe(false)
    expect(isCurrentAttempt(second.key, storage)).toBe(true)
  })

  it('reports a key as current when no record is stored', () => {
    expect(isCurrentAttempt('8a6b1c2e-0000-4000-8000-000000000000', memoryStorage())).toBe(true)
  })

  it('compares with the memory record when storage throws', () => {
    const first = currentAttempt('var_1:2', BLOCKED)
    expect(isCurrentAttempt(first.key, BLOCKED)).toBe(true)
    currentAttempt('var_1:3', BLOCKED)
    expect(isCurrentAttempt(first.key, BLOCKED)).toBe(false)
  })

  it('still answers with a key when storage is blocked', () => {
    expect(currentAttempt('var_1:2', BLOCKED).key).toMatch(UUID)
    expect(() => forgetAttempt(BLOCKED)).not.toThrow()
  })
})
