import { describe, expect, it } from 'vitest'
import { httpsUrl, installmentsSwitchDisabled } from './installments-rules'

describe('installmentsSwitchDisabled', () => {
  it('is disabled while the agreement is pending', () => {
    expect(
      installmentsSwitchDisabled({ enabled: false, status: 'pending', isSwitching: false }),
    ).toBe(true)
  })

  it('is enabled once the agreement is approved', () => {
    expect(
      installmentsSwitchDisabled({ enabled: false, status: 'approved', isSwitching: false }),
    ).toBe(false)
  })

  it('stays usable to switch off a suspended agreement', () => {
    expect(
      installmentsSwitchDisabled({ enabled: true, status: 'suspended', isSwitching: false }),
    ).toBe(false)
  })

  it('is disabled while a change is saving', () => {
    expect(
      installmentsSwitchDisabled({ enabled: false, status: 'approved', isSwitching: true }),
    ).toBe(true)
  })
})

describe('httpsUrl', () => {
  it('keeps an https address', () => {
    expect(httpsUrl('https://partner.example/connect?state=abc')).toBe(
      'https://partner.example/connect?state=abc',
    )
  })

  it('refuses a plain http address', () => {
    expect(httpsUrl('http://partner.example/connect')).toBeNull()
  })

  it('refuses a script address and text that is not an address', () => {
    expect(httpsUrl('javascript:alert(1)')).toBeNull()
    expect(httpsUrl('not a url')).toBeNull()
  })
})
