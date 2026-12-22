import { formatPrice, plural } from '~/lib/format'
import type { CartLine } from '~/lib/types'

function greeting(reference: string): string[] {
  return ['Здравствуйте! Хочу заказать:', `Код заказа: ${reference}`]
}

export function buildOrderMessage(lines: CartLine[], siteUrl: string, reference: string): string {
  const entries = lines.map((line, index) => {
    const details = [line.size ? `Размер ${line.size}` : '', line.color ? `цвет ${line.color}` : '']
      .filter(Boolean)
      .join(', ')
    const parts = [
      `${index + 1}. ${line.name}`,
      ...(details ? [details] : []),
      `${line.quantity} шт. × ${formatPrice(line.priceMinor)} = ${formatPrice(line.priceMinor * line.quantity)}`,
      `${siteUrl}/product/${line.productSlug}`,
    ]
    return parts.join('\n')
  })

  return [...greeting(reference), ...entries, totalLine(lines)].join('\n\n')
}

export const TELEGRAM_TEXT_LIMIT = 3900

export function buildShortOrderMessage(lines: CartLine[], reference: string): string {
  const entries = lines.map((line, index) => {
    const name = [line.name, line.size, line.color].filter(Boolean).join(', ')
    return `${index + 1}. ${name} — ${line.quantity} шт.`
  })
  return [...greeting(reference), entries.join('\n'), totalLine(lines)].join('\n\n')
}

export function telegramOrder(
  lines: CartLine[],
  siteUrl: string,
  reference: string,
): { text: string; needsPaste: boolean } {
  const fullText = buildOrderMessage(lines, siteUrl, reference)
  if (encodeURIComponent(fullText).length <= TELEGRAM_TEXT_LIMIT)
    return { text: fullText, needsPaste: false }
  const shortText = buildShortOrderMessage(lines, reference)
  if (encodeURIComponent(shortText).length <= TELEGRAM_TEXT_LIMIT)
    return { text: shortText, needsPaste: false }
  return {
    text: [
      'Здравствуйте! Хочу сделать заказ, список отправлю следующим сообщением.',
      `Код заказа: ${reference}`,
    ].join('\n\n'),
    needsPaste: true,
  }
}

function totalLine(lines: CartLine[]): string {
  const count = lines.reduce((sum, line) => sum + line.quantity, 0)
  const total = lines.reduce((sum, line) => sum + line.priceMinor * line.quantity, 0)
  return `Итого: ${count} ${plural(count, 'товар', 'товара', 'товаров')} на ${formatPrice(total)}`
}

export function whatsappLink(message: string, phone: string): string {
  return `https://wa.me/${phone}?text=${encodeURIComponent(message)}`
}

export function telegramLink(message: string, username: string, siteUrl: string): string {
  if (username) return `https://t.me/${username}?text=${encodeURIComponent(message)}`
  return `https://t.me/share/url?url=${encodeURIComponent(siteUrl)}&text=${encodeURIComponent(message)}`
}
