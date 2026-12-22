import { afterEach, describe, expect, it, vi } from 'vitest'
import { isDesktop } from '~/lib/desktop'

afterEach(() => {
  vi.unstubAllGlobals()
})

describe('isDesktop', () => {
  it('is false when the browser has no media queries', () => {
    vi.stubGlobal('window', {})
    expect(isDesktop()).toBe(false)
  })

  it('asks for a fine pointer, hover and a wide screen', () => {
    const matchMedia = vi.fn(() => ({ matches: true }))
    vi.stubGlobal('window', { matchMedia })
    expect(isDesktop()).toBe(true)
    expect(matchMedia).toHaveBeenCalledWith(
      '(hover: hover) and (pointer: fine) and (min-width: 1024px)',
    )
  })

  it('is false when the query does not match', () => {
    vi.stubGlobal('window', { matchMedia: () => ({ matches: false }) })
    expect(isDesktop()).toBe(false)
  })
})
