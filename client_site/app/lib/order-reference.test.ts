import { describe, expect, it } from 'vitest'
import { orderReference } from '~/lib/order-reference'
import type { CartLine } from '~/lib/types'

const HOUR = 60 * 60 * 1000

function line(variantId: string, quantity = 1): CartLine {
  return {
    variantId,
    productSlug: 'sharf',
    name: 'Шарф',
    image: '/photos/scarf.webp',
    size: '',
    color: '',
    priceMinor: 120000,
    quantity,
  }
}

describe('orderReference', () => {
  it('makes a code in the M-XXXXXX form without look-alike letters', () => {
    const code = orderReference([line('var_format')], 1_000)
    expect(code).toMatch(/^M-[2-9A-HJKMNP-TV-Z]{6}$/)
  })

  it('keeps the code for the same cart', () => {
    const lines = [line('var_same_1'), line('var_same_2', 2)]
    const first = orderReference(lines, 1_000)
    expect(orderReference(lines, 2_000)).toBe(first)
  })

  it('ignores the order of lines when the cart is the same', () => {
    const first = orderReference([line('var_order_a'), line('var_order_b')], 1_000)
    expect(orderReference([line('var_order_b'), line('var_order_a')], 2_000)).toBe(first)
  })

  it('makes a new code when the cart changes', () => {
    const before = orderReference([line('var_change', 1)], 1_000)
    const after = orderReference([line('var_change', 2)], 2_000)
    expect(after).not.toBe(before)
  })

  it('makes a new code after six hours with the same cart', () => {
    const lines = [line('var_ttl')]
    const first = orderReference(lines, 1_000)
    expect(orderReference(lines, 1_000 + 6 * HOUR - 1)).toBe(first)
    expect(orderReference(lines, 1_000 + 6 * HOUR)).not.toBe(first)
  })
})
