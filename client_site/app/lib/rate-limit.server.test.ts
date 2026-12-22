import { describe, expect, it } from 'vitest'
import { clientLimit, takeRateLimit } from '~/lib/rate-limit.server'

const MINUTE = 60_000

describe('takeRateLimit', () => {
  it('allows the limit inside one minute and blocks the next call', () => {
    const key = 'limit-window-1'
    for (let i = 0; i < 3; i++) expect(takeRateLimit(key, 3, 1_000_000 + i)).toBe(true)
    expect(takeRateLimit(key, 3, 1_000_010)).toBe(false)
  })

  it('allows again once the oldest call leaves the minute', () => {
    const key = 'limit-window-2'
    for (let i = 0; i < 2; i++) takeRateLimit(key, 2, 2_000_000 + i)
    expect(takeRateLimit(key, 2, 2_000_100)).toBe(false)
    expect(takeRateLimit(key, 2, 2_000_000 + MINUTE)).toBe(true)
  })

  it('keeps keys apart', () => {
    takeRateLimit('limit-apart-a', 1, 3_000_000)
    expect(takeRateLimit('limit-apart-a', 1, 3_000_001)).toBe(false)
    expect(takeRateLimit('limit-apart-b', 1, 3_000_001)).toBe(true)
  })
})

describe('clientLimit', () => {
  it('uses the rightmost address that is not private', () => {
    const headers = new Headers({ 'x-forwarded-for': '203.0.113.9, 198.51.100.4, 10.0.0.2' })
    expect(clientLimit(headers)).toEqual({ key: '198.51.100.4', limit: 10 })
  })

  it('reads a public IPv6 address and skips a private mapped one', () => {
    const headers = new Headers({ 'x-forwarded-for': '2001:db8::5, ::ffff:192.168.1.1' })
    expect(clientLimit(headers)).toEqual({ key: '2001:db8::5', limit: 10 })
  })

  it('ignores values that are not addresses', () => {
    const headers = new Headers({ 'x-forwarded-for': '198.51.100.7, <script>' })
    expect(clientLimit(headers)).toEqual({ key: '198.51.100.7', limit: 10 })
  })

  it('falls back to the shared unknown key with a limit of 60', () => {
    expect(clientLimit(new Headers())).toEqual({ key: 'unknown', limit: 60 })
    expect(clientLimit(new Headers({ 'x-forwarded-for': '127.0.0.1, 10.1.2.3' }))).toEqual({
      key: 'unknown',
      limit: 60,
    })
  })
})
