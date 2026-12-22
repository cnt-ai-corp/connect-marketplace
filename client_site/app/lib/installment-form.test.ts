import { describe, expect, it } from 'vitest'
import { checkContact, cleanText, normalizePhone } from '~/lib/installment-form'

const VALID = {
  name: 'Анна',
  phone: '+7 (999) 000-00-00',
  address: 'Москва, Тверская 1',
  comment: '',
  consent: true,
}

describe('checkContact', () => {
  it('accepts a complete form and returns the cleaned contact', () => {
    const result = checkContact({ ...VALID, name: '  Анна\u0007 ', comment: 'Позвоните\nвечером' })
    expect(result).toEqual({
      ok: true,
      contact: {
        name: 'Анна',
        phone: '+79990000000',
        address: 'Москва, Тверская 1',
        comment: 'Позвоните\nвечером',
      },
    })
  })

  it('marks each field that is wrong and nothing else', () => {
    const result = checkContact({
      name: 'А',
      phone: '12345',
      address: 'Мск',
      comment: 'x'.repeat(501),
      consent: false,
    })
    expect(result.ok).toBe(false)
    if (result.ok) return
    expect(Object.keys(result.errors).sort()).toEqual(
      ['address', 'comment', 'consent', 'name', 'phone'].sort(),
    )
  })

  it('needs the consent to be exactly true', () => {
    const result = checkContact({ ...VALID, consent: 'yes' })
    expect(result.ok).toBe(false)
    if (!result.ok) expect(result.errors).toEqual({ consent: expect.any(String) })
  })

  it('counts a name of 100 characters as valid and 101 as too long', () => {
    expect(checkContact({ ...VALID, name: 'а'.repeat(100) }).ok).toBe(true)
    expect(checkContact({ ...VALID, name: 'а'.repeat(101) }).ok).toBe(false)
  })

  it('rejects non-text input without throwing', () => {
    const result = checkContact({ name: 1, phone: null, address: {}, consent: true })
    expect(result.ok).toBe(false)
  })
})

describe('normalizePhone', () => {
  it('drops spaces, brackets, dashes and a non-breaking hyphen', () => {
    expect(normalizePhone('+7 (999) 000\u201100-00')).toBe('+79990000000')
  })

  it('needs 10 to 15 digits', () => {
    expect(normalizePhone('123456789')).toBeNull()
    expect(normalizePhone('1'.repeat(16))).toBeNull()
    expect(normalizePhone('1'.repeat(15))).toBe('1'.repeat(15))
  })
})

describe('cleanText', () => {
  it('removes control characters and keeps line breaks only when asked', () => {
    expect(cleanText('а\nб\u0000', false)).toBe('аб')
    expect(cleanText('а\nб\u0000', true)).toBe('а\nб')
  })
})
