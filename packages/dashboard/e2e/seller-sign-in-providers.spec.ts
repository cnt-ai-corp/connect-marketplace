import { expect, test } from '@playwright/test'
import { SELLER_PANEL } from './helpers'

const START_URL = 'https://login.example.test/start'

test.describe('seller panel — sign-in providers', () => {
  test('offers only the redirect provider when password sign-in is off', async ({ page }) => {
    await page.route('**/api/v3/seller/auth/providers', (route) =>
      route.fulfill({
        json: {
          providers: [
            { key: 'zitadel', kind: 'redirect', label: 'Connect ID', authorization_url: START_URL },
          ],
        },
      }),
    )
    await page.goto(`${SELLER_PANEL}/login`)

    const button = page.getByRole('button', { name: 'Continue with Connect ID' })
    await expect(button).toBeVisible()
    await expect(page.getByLabel(/^password$/i)).toHaveCount(0)

    await page.route(START_URL, (route) => route.fulfill({ body: 'identity provider' }))
    await button.click()
    await expect(page).toHaveURL(START_URL)
  })

  test('shows why a redirect sign-in failed', async ({ page }) => {
    await page.goto(`${SELLER_PANEL}/login?error=account_not_provisioned`)

    await expect(page.getByRole('alert')).toBeVisible()
  })

  test('keeps the password form when providers cannot be listed', async ({ page }) => {
    await page.route('**/api/v3/seller/auth/providers', (route) =>
      route.fulfill({ status: 500, json: {} }),
    )
    await page.goto(`${SELLER_PANEL}/login`)

    await expect(page.getByLabel(/^password$/i)).toBeVisible()
  })
})
