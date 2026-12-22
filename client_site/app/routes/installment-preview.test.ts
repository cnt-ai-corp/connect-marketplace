import { describe, expect, it } from 'vitest'
import { loader } from '~/routes/installment-preview'

const CODE = 'p'.repeat(24)

function get(query: string) {
  return {
    request: new Request(`https://movlaev.test/installment/preview${query}`),
    params: {},
    context: {},
  } as unknown as Parameters<typeof loader>[0]
}

describe('GET /installment/preview', () => {
  it('sets the test buyer cookie and sends the browser to the cart', () => {
    const response = loader(get(`?code=${CODE}`))
    expect(response.status).toBe(303)
    expect(response.headers.get('location')).toBe('/cart')
    expect(response.headers.get('set-cookie')).toBe(
      `installment_preview=${CODE}; HttpOnly; Secure; SameSite=Lax; Path=/; Max-Age=1209600`,
    )
    expect(response.headers.get('cache-control')).toBe('no-store')
    expect(response.headers.get('referrer-policy')).toBe('no-referrer')
    expect(response.headers.get('x-robots-tag')).toBe('noindex')
  })

  it.each([
    ['no code', ''],
    ['a code that is too short', '?code=short'],
    ['a code with forbidden characters', `?code=${'p'.repeat(20)}%2F..%2F`],
    ['a code that is too long', `?code=${'p'.repeat(201)}`],
  ])('answers 404 and sets no cookie for %s', (_, query) => {
    const response = loader(get(query))
    expect(response.status).toBe(404)
    expect(response.headers.get('set-cookie')).toBeNull()
  })
})
