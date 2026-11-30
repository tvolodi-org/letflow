/**
 * ONB-UI-01 — Register Tenant entry point
 *
 * Tests:
 *   1. PLATFORM_ADMIN sees the register-tenant entry in the sidebar nav.
 *   2. A non-PLATFORM_ADMIN user (TASK_WORKER) does NOT see it — absent from DOM.
 *
 * T-3403: the entry is the static nav item "/admin/onboarding/new" while the server's menu carries no
 * server-driven entry for `platform.register_tenant` (the seed switch LETFLOW_SEED_REGISTER_TENANT_V4 is
 * off by default: v3 is seeded, v4 — the one that carries the entry — is not). With v4 seeded the server
 * drives the entry and it REPLACES the static item: the menu shows "/start/platform.register_tenant" and
 * the static item is gone. The spec accepts both, because the web follows the server, not a build flag.
 *
 * No mocks. No MSW. Real Keycloak tokens via getKeycloakToken().
 * Verdict: "screen shows X after Y" — screenshots taken after each action.
 */

import { test, expect } from '@playwright/test'
import { randomUUID } from 'crypto'
import {
  getKeycloakToken,
  loginWithToken,
  navigateSpa,
} from '../pipeline'
import { assertServiceReadiness } from '../helpers'

const API_BASE_URL       = process.env.BPM_TEST_URL     ?? 'http://127.0.0.1:4000'

// ── Tests ─────────────────────────────────────────────────────────────────────

test.describe('ONB-UI-01 — Register Tenant entry point', () => {

  test('PLATFORM_ADMIN sees the register-tenant entry in the sidebar and it leads to the registration', async ({ page, request }) => {
    await assertServiceReadiness(request, API_BASE_URL)

    const token = await getKeycloakToken(request)
    await loginWithToken(page, token)
    await navigateSpa(page, '/admin/users')

    // Wait for the admin shell to settle
    await page.waitForSelector('[data-testid="nav-sidebar"], nav', { timeout: 15_000 })

    await page.screenshot({ path: 'scratch/onb-ui-01-platform-admin-nav.png', fullPage: true })

    // The entry is the static item, or the server-driven one that replaces it (T-3403).
    const staticEntry = page.locator('a[href="/admin/onboarding/new"]')
    const serverEntry = page.locator('a[href="/start/platform.register_tenant"]')
    await expect(staticEntry.or(serverEntry).first()).toBeVisible({ timeout: 10_000 })

    const serverDriven = (await serverEntry.count()) > 0
    // The server-driven entry replaces the static item: they never show together.
    if (serverDriven) await expect(staticEntry).toHaveCount(0)

    if (serverDriven) {
      // The entry starts the process and its first task opens (T-3300).
      await serverEntry.first().click()
      await page.waitForURL(/\/tasks\?task=|\/instances\//, { timeout: 20_000 })
      await page.screenshot({ path: 'scratch/onb-ui-01-register-tenant-task.png', fullPage: true })
      return
    }

    // Clicking it must navigate to /admin/onboarding/new
    await staticEntry.first().click()
    await page.waitForURL(/\/admin\/onboarding\/new/, { timeout: 10_000 })

    await page.screenshot({ path: 'scratch/onb-ui-01-register-tenant-page.png', fullPage: true })

    // Screen shows the "Register Tenant" heading on the form page
    await expect(page.getByRole('heading', { name: /register tenant/i })).toBeVisible()
  })

  test('TASK_WORKER user does NOT see "Register Tenant" in the sidebar (absent from DOM)', async ({ page, request }) => {
    await assertServiceReadiness(request, API_BASE_URL)

    // Use TASK_WORKER credentials — must not have PLATFORM_ADMIN role
    const token = await getKeycloakToken(request, 'worker-user', 'worker-pass')
    await loginWithToken(page, token)
    await navigateSpa(page, '/admin/users')

    // Wait for the shell to render
    await page.waitForSelector('[data-testid="nav-sidebar"], nav', { timeout: 15_000 })

    await page.screenshot({ path: 'scratch/onb-ui-01-task-worker-nav.png', fullPage: true })

    // "Register Tenant" must not appear anywhere in the rendered DOM
    const registerTenantEntry = page
      .getByRole('link', { name: /register tenant/i })
      .or(page.getByRole('button', { name: /register tenant/i }))

    // count() returns 0 immediately if element is not in DOM
    await expect(registerTenantEntry).toHaveCount(0)

    // Additional guard: text content must also be absent
    const bodyText = await page.locator('body').textContent()
    expect(
      bodyText?.toLowerCase().includes('register tenant'),
      'Body text must not contain "Register Tenant" for non-PLATFORM_ADMIN users'
    ).toBe(false)
  })

  test('non-PLATFORM_ADMIN navigating directly to /admin/onboarding/new is redirected away', async ({ page, request }) => {
    const token = await getKeycloakToken(request, 'worker-user', 'worker-pass')
    await loginWithToken(page, token)
    await navigateSpa(page, '/admin/onboarding/new')
    await page.waitForTimeout(2_000)

    await page.screenshot({ path: 'scratch/onb-ui-01-direct-nav-redirect.png', fullPage: true })

    // Must NOT show the registration form — should have redirected to /instances or similar
    const formVisible = await page.locator('form').isVisible().catch(() => false)
    expect(formVisible, 'Non-PLATFORM_ADMIN must not see the registration form when navigating directly').toBe(false)
    expect(page.url()).not.toContain('/admin/onboarding')
  })

  test('non-PLATFORM_ADMIN navigating directly to a progress URL is redirected away', async ({ page, request }) => {
    const token = await getKeycloakToken(request, 'worker-user', 'worker-pass')
    await loginWithToken(page, token)
    await navigateSpa(page, `/admin/onboarding/${randomUUID()}/progress`)
    await page.waitForTimeout(2_000)

    await page.screenshot({ path: 'scratch/onb-ui-01-progress-redirect.png', fullPage: true })

    const progressVisible = await page.locator('[data-testid="progress-screen"], [aria-label*="progress" i]').isVisible().catch(() => false)
    expect(progressVisible, 'Non-PLATFORM_ADMIN must not see progress screen when navigating directly').toBe(false)
    expect(page.url()).not.toContain('/progress')
  })

  test('non-PLATFORM_ADMIN navigating directly to a result URL is redirected away', async ({ page, request }) => {
    const token = await getKeycloakToken(request, 'worker-user', 'worker-pass')
    await loginWithToken(page, token)
    await navigateSpa(page, `/admin/onboarding/${randomUUID()}/result?hostname=test.localhost`)
    await page.waitForTimeout(2_000)

    await page.screenshot({ path: 'scratch/onb-ui-01-result-redirect.png', fullPage: true })

    const resultVisible = await page.locator('[data-testid="result-screen"], [class*="result"]').isVisible().catch(() => false)
    expect(resultVisible, 'Non-PLATFORM_ADMIN must not see result screen when navigating directly').toBe(false)
    expect(page.url()).not.toContain('/result')
  })

})
