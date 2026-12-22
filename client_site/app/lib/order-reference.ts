import type { CartLine } from '~/lib/types'

const ALPHABET = '23456789ABCDEFGHJKMNPQRSTVWXYZ'
const KEY = 'movlaev-order-reference'
const TTL_MS = 6 * 60 * 60 * 1000

interface Stored {
  reference: string
  composition: string
  at: number
}

// Used when localStorage is blocked or full: the code then lives as long as the tab.
let memory: Stored | null = null

function randomCode(): string {
  let code = ''
  const bytes = new Uint8Array(1)
  // Values from 240 up would make some letters more likely than others, so they are redrawn.
  while (code.length < 6) {
    crypto.getRandomValues(bytes)
    if (bytes[0] < 240) code += ALPHABET[bytes[0] % ALPHABET.length]
  }
  return `M-${code}`
}

// Which lines and quantities a cart holds; the same composition means the same order.
export function composition(lines: CartLine[]): string {
  return lines
    .map((line) => `${line.variantId}:${line.quantity}`)
    .sort()
    .join(',')
}

function isStored(value: unknown): value is Stored {
  if (typeof value !== 'object' || value === null) return false
  const stored = value as Record<string, unknown>
  return (
    typeof stored.reference === 'string' &&
    typeof stored.composition === 'string' &&
    typeof stored.at === 'number'
  )
}

function read(): Stored | null {
  try {
    const raw = window.localStorage.getItem(KEY)
    if (raw) {
      const parsed: unknown = JSON.parse(raw)
      if (isStored(parsed)) return parsed
    }
  } catch {
    // Blocked storage or broken JSON: fall back to the tab's memory.
  }
  return memory
}

function write(stored: Stored) {
  memory = stored
  try {
    window.localStorage.setItem(KEY, JSON.stringify(stored))
  } catch {
    // Storage can be full or blocked; the code still lives in memory.
  }
}

// The same cart within six hours keeps its code, so a second tap sends the same order again.
export function orderReference(lines: CartLine[], now = Date.now()): string {
  const key = composition(lines)
  const previous = read()
  if (previous && previous.composition === key && now - previous.at < TTL_MS) {
    return previous.reference
  }
  const stored = { reference: randomCode(), composition: key, at: now }
  write(stored)
  return stored.reference
}
