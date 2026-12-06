import { expect, test } from '@playwright/test'
import { FIXTURE_SELLER_WRITER_EMAIL, sellerLogin } from './helpers'

test.describe('seller panel — API keys', () => {
  test('creates a key, shows its token once, and revokes it', async ({ page }) => {
    const home = await sellerLogin(page, FIXTURE_SELLER_WRITER_EMAIL)
    await page.goto(`${home}/settings/team`)
    await expect(page.getByText('API keys and integrations')).toBeVisible({ timeout: 15_000 })

    const name = `Storefront sync ${Date.now()}`
    await page.getByRole('button', { name: /^create key$/i }).click()
    const form = page.getByRole('dialog', { name: /^create api key$/i })
    await form.getByLabel('Name', { exact: true }).fill(name)
    const scope = form.getByRole('checkbox').first()
    await expect(scope).toBeVisible({ timeout: 15_000 })
    await scope.click()
    await form.getByRole('button', { name: /^create key$/i }).click()

    // The token is shown once, in its own dialog.
    const newKey = page.getByRole('dialog', { name: /^your new key$/i })
    const token = newKey.getByLabel('New API key')
    await expect(token).toHaveValue(/^csk_/, { timeout: 15_000 })
    const value = await token.inputValue()
    await expect(newKey.getByText(/copy it now/i)).toBeVisible()
    await newKey.getByRole('button', { name: /^done$/i }).click()
    await expect(newKey).toBeHidden()

    // After closing, the list shows the key, and the token is gone from the page.
    const row = page.getByRole('row').filter({ hasText: name })
    await expect(row).toContainText(/active/i, { timeout: 15_000 })
    await expect(page.locator('body')).not.toContainText(value)

    await row.getByRole('button', { name: /^revoke$/i }).click()
    const confirm = page.getByRole('dialog', { name: /^revoke this api key\?$/i })
    await confirm.getByRole('button', { name: /^revoke$/i }).click()
    await expect(row).toContainText(/revoked/i, { timeout: 15_000 })
  })
})
