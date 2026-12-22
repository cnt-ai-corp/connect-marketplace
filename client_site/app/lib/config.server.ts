import type { SiteConfig, SiteSettings } from '~/lib/types'

const TELEGRAM_USERNAME = /^[A-Za-z0-9_]{5,32}$/
const TELEGRAM_PHONE = /^\+?\d{10,15}$/

// Marketplace settings win over the OWNER_* variables, key by key.
export function getSiteConfig(settings: SiteSettings = {}): SiteConfig {
  const siteUrl = (process.env.SITE_URL || 'https://movlaev.ru').replace(/\/+$/, '')
  const ownerWhatsapp =
    (settings.whatsapp ?? '').replace(/\D/g, '') ||
    (process.env.OWNER_WHATSAPP ?? '').replace(/\D/g, '')
  const ownerTelegram =
    telegramContact(settings.telegram ?? '') ||
    telegramContact(process.env.OWNER_TELEGRAM ?? '') ||
    (ownerWhatsapp ? `+${ownerWhatsapp}` : '')
  return { siteUrl, ownerWhatsapp, ownerTelegram }
}

// A phone number (with spaces, brackets or dashes, including the non-breaking U+2011) becomes `+digits`.
export function telegramContact(raw: string): string {
  const phone = raw.replace(/[\s()\-\u2011]/g, '')
  if (TELEGRAM_PHONE.test(phone)) return `+${phone.replace(/^\+/, '')}`
  const username = raw.replace(/^\s*@?/, '').replace(/\s/g, '')
  return TELEGRAM_USERNAME.test(username) ? username : ''
}
