import { describe, expect, it } from 'vitest'
import { isFinished, NOT_FOUND_COPY, resultCopy } from '~/lib/installment-copy'

const state = (
  status: 'waiting' | 'finishing' | 'completed' | 'declined' | 'checking',
  order: string | null = null,
) => ({
  status,
  order_number: order,
  total: null,
  currency: null,
})

describe('resultCopy', () => {
  it('says the purchase was not found when there is no cookie or the token is unknown', () => {
    expect(resultCopy(null)).toEqual(NOT_FOUND_COPY)
    expect(NOT_FOUND_COPY.title).toBe('Не нашли оформление в этом браузере')
    expect(NOT_FOUND_COPY.text).toBe('Напишите продавцу, он поможет найти заказ.')
  })

  it.each([
    ['waiting', 'Ждём подпись договора'],
    ['finishing', 'Оформление проверяется'],
    ['declined', 'Рассрочка не оформлена'],
    ['checking', 'Оформление проверяется'],
  ] as const)('shows the title for %s', (status, title) => {
    expect(resultCopy(state(status)).title).toBe(title)
  })

  it('shows the order number once the purchase is completed', () => {
    const copy = resultCopy(state('completed', 'R-1042'))
    expect(copy.title).toBe('Заказ оформлен в рассрочку')
    expect(copy.text).toContain('R-1042')
  })

  it('shows a status it does not know as «checking», not as an error', () => {
    const unknown = {
      status: 'reviewing' as never,
      order_number: null,
      total: null,
      currency: null,
    }
    expect(resultCopy(unknown)).toEqual(resultCopy(state('checking')))
    expect(resultCopy({ ...unknown, status: 'toString' as never })).toEqual(
      resultCopy(state('checking')),
    )
  })

  it('tells a declined buyer that the cart is kept, without a reason', () => {
    const copy = resultCopy(state('declined'))
    expect(copy.text).toBe('Корзина сохранена. Выберите другой способ.')
    expect(`${copy.title} ${copy.text}`).not.toMatch(/одобр|причин/i)
  })

  it('never says the purchase was paid or debited', () => {
    const all = [
      resultCopy(null),
      resultCopy(state('waiting')),
      resultCopy(state('finishing')),
      resultCopy(state('completed', 'R-1')),
      resultCopy(state('declined')),
      resultCopy(state('checking')),
    ]
    for (const copy of all) {
      const text = `${copy.title} ${copy.text}`.toLowerCase()
      expect(text).not.toContain('оплач')
      expect(text).not.toContain('списа')
    }
  })
})

describe('isFinished', () => {
  it('is true only for completed and declined purchases', () => {
    expect(isFinished(state('completed', 'R-1'))).toBe(true)
    expect(isFinished(state('declined'))).toBe(true)
    expect(isFinished(state('waiting'))).toBe(false)
    expect(isFinished(state('checking'))).toBe(false)
    expect(isFinished(null)).toBe(false)
  })
})
