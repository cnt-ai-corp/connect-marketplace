import { createElement } from 'react'
import { renderToStaticMarkup } from 'react-dom/server'
import { describe, expect, it } from 'vitest'
import { InstallmentLink } from '~/components/installment-link'

describe('InstallmentLink', () => {
  it('is not shown when the installment is unavailable', () => {
    expect(renderToStaticMarkup(createElement(InstallmentLink, { available: false }))).toBe('')
  })

  it('links to the installment page when it is available', () => {
    const html = renderToStaticMarkup(createElement(InstallmentLink, { available: true }))
    expect(html).toContain('href="/installment"')
    expect(html).toContain('Купить в рассрочку')
  })
})
