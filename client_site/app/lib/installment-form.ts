export interface InstallmentContact {
  name: string
  phone: string
  address: string
  comment: string
}

export type ContactField = keyof InstallmentContact | 'consent'
export type ContactErrors = Partial<Record<ContactField, string>>

export type ContactCheck =
  | { ok: true; contact: InstallmentContact }
  | { ok: false; errors: ContactErrors }

export const NAME_LENGTH = { min: 2, max: 100 }
export const ADDRESS_LENGTH = { min: 5, max: 300 }
export const COMMENT_MAX = 500

const PHONE_SEPARATORS = /[\s()\-\u2011]/g
const PHONE = /^\+?\d{10,15}$/

export const MESSAGES: Record<ContactField, string> = {
  name: 'Введите имя: от 2 до 100 знаков',
  phone: 'Введите телефон: от 10 до 15 цифр',
  address: 'Введите город и адрес: от 5 до 300 знаков',
  comment: 'Комментарий: не больше 500 знаков',
  consent: 'Нужно согласие на обработку данных',
}

function length(value: string): number {
  return Array.from(value).length
}

// Removes control characters (a line break stays in the comment only) and surrounding spaces.
export function cleanText(value: string, keepLineBreaks = false): string {
  const kept = Array.from(value).filter((char) => {
    const code = char.codePointAt(0) ?? 0
    if (code === 0x7f) return false
    if (code < 0x20) return keepLineBreaks && char === '\n'
    return true
  })
  return kept.join('').trim()
}

// The phone must be written as `+` (optional) and 10–15 digits once spaces, brackets and dashes are gone.
export function normalizePhone(value: string): string | null {
  const phone = value.replace(PHONE_SEPARATORS, '')
  return PHONE.test(phone) ? phone : null
}

// The same rules run in the browser (for messages under the fields) and on the server (for the request).
export function checkContact(input: {
  name: unknown
  phone: unknown
  address: unknown
  comment?: unknown
  consent: unknown
}): ContactCheck {
  const errors: ContactErrors = {}
  const name = typeof input.name === 'string' ? cleanText(input.name) : ''
  const phone = typeof input.phone === 'string' ? normalizePhone(cleanText(input.phone)) : null
  const address = typeof input.address === 'string' ? cleanText(input.address) : ''
  const comment = typeof input.comment === 'string' ? cleanText(input.comment, true) : ''

  if (length(name) < NAME_LENGTH.min || length(name) > NAME_LENGTH.max) errors.name = MESSAGES.name
  if (phone === null) errors.phone = MESSAGES.phone
  if (length(address) < ADDRESS_LENGTH.min || length(address) > ADDRESS_LENGTH.max) {
    errors.address = MESSAGES.address
  }
  if (length(comment) > COMMENT_MAX) errors.comment = MESSAGES.comment
  if (input.consent !== true) errors.consent = MESSAGES.consent

  if (Object.keys(errors).length > 0 || phone === null) return { ok: false, errors }
  return { ok: true, contact: { name, phone, address, comment } }
}
