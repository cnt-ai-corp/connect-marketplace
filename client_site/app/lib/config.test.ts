import { afterEach, describe, expect, it, vi } from 'vitest'
import { getSiteConfig } from '~/lib/config.server'

function setOwner(telegram: string, whatsapp = '') {
  vi.stubEnv('OWNER_TELEGRAM', telegram)
  vi.stubEnv('OWNER_WHATSAPP', whatsapp)
  return getSiteConfig().ownerTelegram
}

describe('getSiteConfig ownerTelegram', () => {
  afterEach(() => {
    vi.unstubAllEnvs()
  })

  it('turns a phone number with spaces and brackets into +digits', () => {
    expect(setOwner('+7 (999) 000-00-00')).toBe('+79990000000')
  })

  it('accepts a non-breaking hyphen (U+2011) in the phone number', () => {
    expect(setOwner('+7\u2011999\u2011000\u201100\u201100')).toBe('+79990000000')
  })

  it('turns a username with @ into the bare username', () => {
    expect(setOwner('@shop_name')).toBe('shop_name')
  })

  it('takes the WhatsApp number when the Telegram value is empty', () => {
    expect(setOwner('', '+7 (999) 000-00-00')).toBe('+79990000000')
  })

  it('returns an empty string when both values are empty', () => {
    expect(setOwner('', '')).toBe('')
  })
})
