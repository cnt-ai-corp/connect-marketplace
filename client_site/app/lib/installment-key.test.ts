import { describe, expect, it } from 'vitest'
import { attemptKey, forgetAttempt } from '~/lib/installment-key'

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

describe('attemptKey', () => {
  it('keeps the key while the cart stays the same', () => {
    const storage = memoryStorage()
    const first = attemptKey('var_1:2', storage)
    expect(attemptKey('var_1:2', storage)).toBe(first)
    expect(first).toMatch(/^[0-9a-f-]{36}$/)
  })

  it('makes a new key when the cart changes', () => {
    const storage = memoryStorage()
    const first = attemptKey('var_1:2', storage)
    expect(attemptKey('var_1:3', storage)).not.toBe(first)
  })

  it('makes a new key when the programme changes, with the same lines', () => {
    const storage = memoryStorage()
    const bnpl = attemptKey('var_1:2|bnpl', storage)
    expect(attemptKey('var_1:2|murabaha', storage)).not.toBe(bnpl)
  })

  it('makes a new key after the attempt is forgotten', () => {
    const storage = memoryStorage()
    const first = attemptKey('var_1:2', storage)
    forgetAttempt(storage)
    expect(attemptKey('var_1:2', storage)).not.toBe(first)
  })

  it('still answers with a key when storage is blocked', () => {
    expect(attemptKey('var_1:2', BLOCKED)).toMatch(/^[0-9a-f-]{36}$/)
    expect(() => forgetAttempt(BLOCKED)).not.toThrow()
  })
})
