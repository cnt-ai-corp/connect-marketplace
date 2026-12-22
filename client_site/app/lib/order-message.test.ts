import { describe, expect, it } from 'vitest'
import {
  buildOrderMessage,
  TELEGRAM_TEXT_LIMIT,
  telegramLink,
  telegramOrder,
  whatsappLink,
} from '~/lib/order-message'
import type { CartLine } from '~/lib/types'

const SITE = 'https://movlaev.ru'

const sweater: CartLine = {
  variantId: 'var_1',
  productSlug: 'svitshot-seryi',
  name: 'Свитшот серый',
  image: '/photos/sweater.webp',
  size: 'L',
  color: 'Серый',
  priceMinor: 269900,
  quantity: 2,
}

const scarf: CartLine = {
  variantId: 'var_2',
  productSlug: 'sharf',
  name: 'Шарф & #1 + тёплый',
  image: '/photos/scarf.webp',
  size: '',
  color: '',
  priceMinor: 120000,
  quantity: 1,
}

describe('buildOrderMessage', () => {
  it('writes the full order text for one line with quantity 2', () => {
    const text = buildOrderMessage([sweater], SITE)
    expect(text).toBe(
      [
        'Здравствуйте! Хочу заказать:',
        '',
        '1. Свитшот серый',
        'Размер L, цвет Серый',
        '2 шт. × 2\u00a0699\u00a0₽ = 5\u00a0398\u00a0₽',
        'https://movlaev.ru/product/svitshot-seryi',
        '',
        'Итого: 2 товара на 5\u00a0398\u00a0₽',
      ].join('\n'),
    )
  })

  it('numbers lines and skips empty size and colour', () => {
    const text = buildOrderMessage([sweater, scarf], SITE)
    expect(text).toContain(
      '2. Шарф & #1 + тёплый\n1 шт. × 1\u00a0200\u00a0₽ = 1\u00a0200\u00a0₽\nhttps://movlaev.ru/product/sharf',
    )
    expect(text.endsWith('Итого: 3 товара на 6\u00a0598\u00a0₽')).toBe(true)
  })

  it('uses the singular form for one item', () => {
    expect(buildOrderMessage([scarf], SITE)).toContain('Итого: 1 товар на 1\u00a0200\u00a0₽')
  })
})

describe('whatsappLink', () => {
  const message = 'Привет & #1 + тест'

  it('puts the phone number and the encoded text in the link', () => {
    const link = whatsappLink(message, '79001234567')
    expect(link.startsWith('https://wa.me/79001234567?text=')).toBe(true)
    expect(new URL(link).searchParams.get('text')).toBe(message)
  })

  it('works without a phone number', () => {
    const link = whatsappLink(message, '')
    expect(link.startsWith('https://wa.me/?text=')).toBe(true)
    expect(new URL(link).searchParams.get('text')).toBe(message)
  })
})

describe('telegramLink', () => {
  const message = 'Заказ: 2 шт. & #5 + итого'

  it('opens the owner chat when a username is set', () => {
    const link = telegramLink(message, 'shop_owner', SITE)
    expect(link.startsWith('https://t.me/shop_owner?text=')).toBe(true)
    expect(new URL(link).searchParams.get('text')).toBe(message)
  })

  it('opens the share picker without a username', () => {
    const link = telegramLink(message, '', SITE)
    const url = new URL(link)
    expect(url.origin + url.pathname).toBe('https://t.me/share/url')
    expect(url.searchParams.get('url')).toBe(SITE)
    expect(url.searchParams.get('text')).toBe(message)
  })

  it('opens the owner chat by phone number', () => {
    const link = telegramLink('Привет', '+79990000000', SITE)
    expect(link.startsWith('https://t.me/+79990000000?text=')).toBe(true)
    expect(new URL(link).searchParams.get('text')).toBe('Привет')
  })
})

function makeLines(count: number): CartLine[] {
  return Array.from({ length: count }, (_, index) => ({
    ...sweater,
    variantId: `var_${index}`,
    productSlug: `tovar-${index}`,
    name: `Свитшот серый модель номер ${index + 1}`,
  }))
}

describe('telegramOrder', () => {
  it('sends the full order when it fits', () => {
    const result = telegramOrder([sweater], SITE)
    expect(result).toEqual({ text: buildOrderMessage([sweater], SITE), needsPaste: false })
    expect(encodeURIComponent(result.text).length).toBeLessThanOrEqual(TELEGRAM_TEXT_LIMIT)
  })

  it('sends a short list with every product when the full order is too long', () => {
    const lines = makeLines(12)
    const result = telegramOrder(lines, SITE)
    expect(result.needsPaste).toBe(false)
    expect(result.text).not.toBe(buildOrderMessage(lines, SITE))
    for (const line of lines) expect(result.text).toContain(`${line.name}, L, Серый — 2 шт.`)
    expect(encodeURIComponent(result.text).length).toBeLessThanOrEqual(TELEGRAM_TEXT_LIMIT)
  })

  it('asks to paste the list when even the short order is too long', () => {
    const result = telegramOrder(makeLines(60), SITE)
    expect(result.needsPaste).toBe(true)
    expect(encodeURIComponent(result.text).length).toBeLessThanOrEqual(TELEGRAM_TEXT_LIMIT)
  })
})
