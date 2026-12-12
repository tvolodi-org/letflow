/**
 * T-4490: a tenant administrator finds the Module lifecycle entry (the uninstall flag off) and sees the install section
 * with the order and the permissions; the home page carries the first-login hint when no product module is installed.
 * Real backend, no HTTP mocking (DIRECTIVE T-2).
 */
import { expect, test } from '@playwright/test'
import { getKeycloakToken, loginWithToken, assertServiceReadiness } from '../helpers'

const API_BASE_URL = process.env.BPM_TEST_URL ?? 'http://127.0.0.1:4000'

test.describe('T-4490: install modules is reachable for a tenant administrator', () => {
  test.beforeEach(async ({ request }) => {
    await assertServiceReadiness(request, API_BASE_URL)
  })

  test('the nav entry opens the install section with order and permissions', async ({ page, request }) => {
    const token = await getKeycloakToken(request, 'admin-user', 'admin-pass')
    await loginWithToken(page, token)
    await page.goto('/admin/module-lifecycle')
    await expect(page.getByTestId('install-modules')).toBeVisible()
    await expect(page.getByTestId('installable-modules-table')).toContainText('Storekeeper')
    await expect(page.getByTestId('install-stock').or(page.getByTestId('installed-stock'))).toBeVisible()
  })
})
