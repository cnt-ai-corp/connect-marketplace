import { describe, expect, it } from 'vitest'
import { httpsUrl, toPrograms, toSummary } from '~/lib/installment-view'

const PAYMENT = (n: number) => ({ n, due_date: `2026-01-0${n}`, amount: 600000 })

const PROGRAM = {
  program: 'bnpl',
  title: 'Рассрочка без наценки',
  subtitle: '4 платежа',
  example: {
    plan_title: 'План 4',
    down_payment: 600000,
    markup: 0,
    total_amount: 2400000,
    schedule: [PAYMENT(1), PAYMENT(2), PAYMENT(3), PAYMENT(4)],
  },
}

const SUMMARY = {
  partner_title: 'Партнёр',
  program: 'murabaha',
  plan_title: 'План 6',
  down_payment: 100000,
  markup: 5000,
  regular_payment: 200000,
  last_due_date: '2026-06-01',
  total_amount: 1305000,
  schedule: [PAYMENT(1)],
}

describe('toPrograms', () => {
  it('converts the marketplace programmes to the view shape', () => {
    const [first] = toPrograms([PROGRAM])
    expect(first.program).toBe('bnpl')
    expect(first.example.planTitle).toBe('План 4')
    expect(first.example.schedule[0]).toEqual({ n: 1, dueDate: '2026-01-01', amount: 600000 })
  })

  it('treats an answer without a list as no programmes', () => {
    expect(toPrograms(undefined)).toEqual([])
    expect(toPrograms('bnpl')).toEqual([])
  })

  it('drops a programme with an unknown code or a broken schedule', () => {
    expect(toPrograms([{ ...PROGRAM, program: 'loan' }])).toEqual([])
    expect(toPrograms([{ ...PROGRAM, example: { ...PROGRAM.example, schedule: [{}] } }])).toEqual(
      [],
    )
  })
})

describe('toSummary', () => {
  it('is null when the marketplace sends no summary', () => {
    expect(toSummary(null)).toBeNull()
    expect(toSummary(undefined)).toBeNull()
  })

  it('converts a summary', () => {
    expect(toSummary(SUMMARY)).toMatchObject({
      partnerTitle: 'Партнёр',
      program: 'murabaha',
      regularPayment: 200000,
      lastDueDate: '2026-06-01',
    })
  })

  it('is null when a figure is missing', () => {
    expect(toSummary({ ...SUMMARY, markup: undefined })).toBeNull()
  })
})

describe('httpsUrl', () => {
  it('keeps only https addresses', () => {
    expect(httpsUrl('https://pay.test/x')).toBe('https://pay.test/x')
    expect(httpsUrl('http://pay.test/x')).toBeNull()
    expect(httpsUrl(null)).toBeNull()
    expect(httpsUrl('not a url')).toBeNull()
  })
})
