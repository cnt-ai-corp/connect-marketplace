import { formatPrice, plural } from '~/lib/format'
import type { CartLine } from '~/lib/types'

export function buildOrderMessage(lines: CartLine[], siteUrl: string): string {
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

  return ['Здравствуйте! Хочу заказать:', ...entries, totalLine(lines)].join('\n\n')
}

export const TELEGRAM_TEXT_LIMIT = 3900

export function buildShortOrderMessage(lines: CartLine[]): string {
  const entries = lines.map((line, index) => {
    const name = [line.name, line.size, line.color].filter(Boolean).join(', ')
    return `${index + 1}. ${name} — ${line.quantity} шт.`
  })
  return ['Здравствуйте! Хочу заказать:', entries.join('\n'), totalLine(lines)].join('\n\n')
}

export function telegramOrder(
  lines: CartLine[],
  siteUrl: string,
): { text: string; needsPaste: boolean } {
  const fullText = buildOrderMessage(lines, siteUrl)
  if (encodeURIComponent(fullText).length <= TELEGRAM_TEXT_LIMIT)
    return { text: fullText, needsPaste: false }
  const shortText = buildShortOrderMessage(lines)
  if (encodeURIComponent(shortText).length <= TELEGRAM_TEXT_LIMIT)
    return { text: shortText, needsPaste: false }
  return {
    text: 'Здравствуйте! Хочу сделать заказ, список отправлю следующим сообщением.',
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
