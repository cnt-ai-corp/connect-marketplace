import { describe, expect, it } from 'vitest'
import { formatPrice, plural } from '~/lib/format'

describe('formatPrice', () => {
  it('groups thousands with non-breaking spaces and adds the ruble sign', () => {
    expect(formatPrice(1199900)).toBe('11\u00a0999\u00a0₽')
  })
})

describe('plural', () => {
  const pick = (n: number) => plural(n, 'товар', 'товара', 'товаров')
  it('uses the right form for each number', () => {
    expect(pick(1)).toBe('товар')
    expect(pick(2)).toBe('товара')
    expect(pick(5)).toBe('товаров')
    expect(pick(11)).toBe('товаров')
    expect(pick(21)).toBe('товар')
  })
})
