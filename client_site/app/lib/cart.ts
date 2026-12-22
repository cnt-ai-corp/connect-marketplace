import { useSyncExternalStore } from 'react'
import type { CartLine } from '~/lib/types'

const KEY = 'movlaev-cart-v2'
// Old carts may hold product ids that no longer exist, so they are dropped, not migrated.
const OLD_KEY = 'movlaev-cart-v1'
const MAX_QUANTITY = 99
const EMPTY: CartLine[] = []

let snapshot: CartLine[] | null = null
const listeners = new Set<() => void>()

function isCartLine(value: unknown): value is CartLine {
  if (typeof value !== 'object' || value === null) return false
  const line = value as Record<string, unknown>
  return (
    typeof line.variantId === 'string' &&
    typeof line.productSlug === 'string' &&
    typeof line.name === 'string' &&
    typeof line.image === 'string' &&
    typeof line.size === 'string' &&
    typeof line.color === 'string' &&
    Number.isInteger(line.priceMinor) &&
    Number.isInteger(line.quantity) &&
    (line.quantity as number) >= 1 &&
    (line.quantity as number) <= MAX_QUANTITY
  )
}

function read(): CartLine[] {
  try {
    window.localStorage.removeItem(OLD_KEY)
    const raw = window.localStorage.getItem(KEY)
    if (!raw) return EMPTY
    const parsed: unknown = JSON.parse(raw)
    return Array.isArray(parsed) ? parsed.filter(isCartLine) : EMPTY
  } catch {
    return EMPTY
  }
}

function current(): CartLine[] {
  if (snapshot === null) snapshot = read()
  return snapshot
}

function emit() {
  for (const listener of listeners) listener()
}

function write(lines: CartLine[]) {
  snapshot = lines
  try {
    window.localStorage.setItem(KEY, JSON.stringify(lines))
  } catch {
    // Storage can be full or blocked; the cart still works until the tab closes.
  }
  emit()
}

function subscribe(listener: () => void) {
  listeners.add(listener)
  const onStorage = (event: StorageEvent) => {
    if (event.key === KEY || event.key === null) {
      snapshot = null
      emit()
    }
  }
  window.addEventListener('storage', onStorage)
  return () => {
    listeners.delete(listener)
    window.removeEventListener('storage', onStorage)
  }
}

function getServerSnapshot() {
  return EMPTY
}

function setQuantity(variantId: string, quantity: number) {
  const lines = current()
  if (!lines.some((line) => line.variantId === variantId)) return
  const next = Math.trunc(quantity)
  if (next < 1) {
    write(lines.filter((line) => line.variantId !== variantId))
    return
  }
  const clamped = Math.min(MAX_QUANTITY, next)
  write(lines.map((line) => (line.variantId === variantId ? { ...line, quantity: clamped } : line)))
}

function add(line: Omit<CartLine, 'quantity'>) {
  const lines = current()
  const existing = lines.find((item) => item.variantId === line.variantId)
  if (existing) {
    setQuantity(line.variantId, existing.quantity + 1)
    return
  }
  write([...lines, { ...line, quantity: 1 }])
}

function remove(variantId: string) {
  setQuantity(variantId, 0)
}

function clear() {
  write([])
}

export function useCart() {
  const lines = useSyncExternalStore(subscribe, current, getServerSnapshot)
  return {
    lines,
    count: lines.reduce((sum, line) => sum + line.quantity, 0),
    totalMinor: lines.reduce((sum, line) => sum + line.priceMinor * line.quantity, 0),
    add,
    setQuantity,
    remove,
    clear,
  }
}
