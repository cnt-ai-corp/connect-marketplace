const WINDOW_MS = 60_000
const MAX_KEYS = 10_000
const UNKNOWN_CLIENT_LIMIT = 60
const CLIENT_LIMIT = 10

const hits = new Map<string, number[]>()
let lastSweep = 0

const IP = /^(\d{1,3}\.){3}\d{1,3}$|^[0-9a-f]*:[0-9a-f:.]*$/i
const PRIVATE_IPV4 = /^(10\.|127\.|0\.|169\.254\.|192\.168\.|172\.(1[6-9]|2\d|3[01])\.)/
const PRIVATE_IPV6 = /^(::1$|f[cd]|fe[89ab])/i

function sweep(now: number) {
  if (now - lastSweep < WINDOW_MS) return
  lastSweep = now
  for (const [key, times] of hits) {
    const recent = times.filter((time) => now - time < WINDOW_MS)
    if (recent.length > 0) hits.set(key, recent)
    else hits.delete(key)
  }
}

// False when the key already used its limit within the last minute. Past MAX_KEYS, the oldest key is forgotten.
export function takeRateLimit(key: string, limit: number, now = Date.now()): boolean {
  sweep(now)
  const recent = (hits.get(key) ?? []).filter((time) => now - time < WINDOW_MS)
  if (recent.length >= limit) return false
  if (!hits.has(key) && hits.size >= MAX_KEYS) {
    const oldest = hits.keys().next().value
    if (oldest !== undefined) hits.delete(oldest)
  }
  recent.push(now)
  hits.set(key, recent)
  return true
}

function isPrivate(ip: string): boolean {
  return PRIVATE_IPV4.test(ip.replace(/^::ffff:/i, '')) || PRIVATE_IPV6.test(ip)
}

// The proxy in front of the site appends the visitor's address: the rightmost one that is not private.
export function clientLimit(headers: Headers): { key: string; limit: number } {
  const addresses = (headers.get('x-forwarded-for') ?? '').split(',').map((part) => part.trim())
  for (const address of addresses.reverse()) {
    if (IP.test(address) && !isPrivate(address)) return { key: address, limit: CLIENT_LIMIT }
  }
  return { key: 'unknown', limit: UNKNOWN_CLIENT_LIMIT }
}
