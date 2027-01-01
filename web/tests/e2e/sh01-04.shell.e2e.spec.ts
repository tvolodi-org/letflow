/**
 * E2E tests — Stage F1: Application Shell & Authentication
 * Requirements: SH-01, SH-02, SH-03, SH-04
 * Run: WF02-shf1a-20260528
 *
 * Directive T-2 compliance:
 *   - No MSW, no axios-mock-adapter, no manual fetch intercepts.
 *   - No page.route() stubs for any API endpoint.
 *   - Authentication is handled via Keycloak OIDC (signinRedirect).
 *   - Tests use real Keycloak tokens obtained via password grant.
 *
 * Directive T-3 compliance:
 *   - After every significant UI action a screenshot is taken and the visible
 *     DOM is asserted.  Every verdict is stated as "screen shows X after Y".
 *
 * Authentication:
 *   - The login page (/login) has been removed. Authentication is handled
 *     exclusively via Keycloak OIDC redirect.
 *   - ProtectedRoute triggers signinRedirect() when no session is present.
 *   - Tests authenticate via sessionStorage bridge (helpers.ts).
 */

import { test, expect, type Page, type APIRequestContext } from '@playwright/test'
import { getKeycloakToken, loginWithToken, BPM_IDP_CLIENT_ID } from './helpers'

const SCREENSHOTS_DIR = 'tests/screenshots'

async function shot(page: Page, name: string): Promise<void> {
  await page.screenshot({ path: `${SCREENSHOTS_DIR}/${name}.png` })
}

/** REQ-945: the entries of Company administration sit in branches of the menu, and a closed branch draws no link.
 *  Open every branch before reading the links (the pattern of nav-role-walk.e2e.spec.ts::openMenuGroups).
 *  The menu draws its entries only after the answer of /me/access arrives, so the first entry is waited for before
 *  the loop: count() does not wait, and a loop over a menu that is not drawn yet opens nothing. */
async function openMenuGroups(page: Page): Promise<void> {
  await expect(page.locator('nav[aria-label="Main"] a').first()).toBeVisible({ timeout: 15_000 })
  const closed = page.locator('nav[aria-label="Main"] .lf-sidenav__branch[aria-expanded="false"]')
  for (let attempt = 0; attempt < 25; attempt += 1) {
    if ((await closed.count()) === 0) return
    await closed.first().click()
  }
}

// ── Role-based login helper ───────────────────────────────────────────────────

/**
 * Log in as a specific user by obtaining a real Keycloak token.
 * Uses the E2E session injection mechanism (sessionStorage bridge).
 */
async function loginAsRole(
  page: Page,
  request: APIRequestContext,
  username: string,
  password: string,
): Promise<string> {
  const token = await getKeycloakToken(request, username, password)
  await loginWithToken(page, token)
  return token
}

// Pre-built test user credentials matching Keycloak realm configuration
const USER_TASK_WORKER = { username: 'task-worker', password: 'task-worker-pass' }
const USER_PLATFORM_ADMIN = { username: 'admin-user', password: 'admin-pass' }
const USER_PROCESS_DESIGNER = { username: 'process-designer', password: 'process-designer-pass' }

// ── SH-01: OIDC-based authentication ──────────────────────────────────────────

test.describe('SH-01 — OIDC authentication redirect', () => {
  test('TC-SH01-01: unauthenticated user visiting / is redirected to Keycloak', async ({ page }) => {
    // Intercept the Keycloak authorization endpoint to capture the redirect URL
    // without completing the full OIDC flow (no live Keycloak interaction needed).
    let capturedUrl = ''
    await page.route('**/realms/**/protocol/openid-connect/auth**', async (route) => {
      capturedUrl = route.request().url()
      await route.abort('aborted')
    })

    await page.goto('/')

    // The ProtectedRoute detects no session and calls signinRedirect()
    // which navigates to the Keycloak authorization endpoint.
    // Wait briefly for the redirect to be initiated.
    await page.waitForTimeout(2000)

    // Verify that a redirect to Keycloak was attempted
    expect(capturedUrl).toContain('realms')
    expect(capturedUrl).toContain('openid-connect/auth')
    expect(capturedUrl).toContain(`client_id=${BPM_IDP_CLIENT_ID}`)
    expect(capturedUrl).toContain('response_type=code')
    expect(capturedUrl).toContain('redirect_uri=')
    expect(capturedUrl).toContain('%2Fauth%2Fcallback')

    await shot(page, 'SH01-01-oidc-redirect-initiated')
    // VERDICT: Unauthenticated visit to / triggers signinRedirect() to Keycloak
  })

  test('TC-SH01-02: authenticated user sees workspace after OIDC login', async ({ page, request }) => {
    await loginAsRole(page, request, USER_TASK_WORKER.username, USER_TASK_WORKER.password)

    // Screen shows the AppShell (sidebar present with at least one nav link)
    await expect(page.getByRole('link', { name: 'My Tasks' })).toBeVisible()
    // URL is at the workspace root
    await expect(page).toHaveURL('/')

    await shot(page, 'SH01-02-workspace-after-oidc-login')
    // VERDICT: Screen shows AppShell sidebar with "My Tasks" after OIDC login
  })

  test('TC-SH01-03: session injection via sessionStorage restores session', async ({ page, request }) => {
    const token = await getKeycloakToken(request, USER_PLATFORM_ADMIN.username, USER_PLATFORM_ADMIN.password)

    // Inject session via sessionStorage bridge (same mechanism as loginWithToken)
    await loginWithToken(page, token)

    // Verify authenticated state
    await expect(page.getByTestId('user-display-name')).toBeVisible()
    await expect(page).toHaveURL('/')

    await shot(page, 'SH01-03-session-injection-works')
    // VERDICT: Session injection via sessionStorage restores authenticated state
  })
})

// ── SH-02: Session expiry handling ────────────────────────────────────────────

test.describe('SH-02 — Session expiry handling', () => {
  test('TC-SH02-01: auth:session-expired event triggers OIDC re-login redirect', async ({ page, request }) => {
    // Login first
    await loginAsRole(page, request, USER_TASK_WORKER.username, USER_TASK_WORKER.password)
    await expect(page.getByRole('link', { name: 'My Tasks' })).toBeVisible()

    // Intercept the Keycloak redirect that session-expired will trigger
    let capturedUrl = ''
    await page.route('**/realms/**/protocol/openid-connect/auth**', async (route) => {
      capturedUrl = route.request().url()
      await route.abort('aborted')
    })

    // Simulate session expiry by dispatching the event that client.ts fires
    await page.evaluate(() =>
      window.dispatchEvent(new CustomEvent('auth:session-expired')),
    )

    // Wait for the redirect to be initiated
    await page.waitForTimeout(2000)

    // The session-expired handler now calls signinRedirect() instead of navigating to /login
    expect(capturedUrl).toContain('realms')
    expect(capturedUrl).toContain('openid-connect/auth')

    await shot(page, 'SH02-01-session-expired-triggers-oidc-redirect')
    // VERDICT: auth:session-expired event triggers signinRedirect() to Keycloak
  })
})

// ── SH-03: Role-aware navigation ──────────────────────────────────────────────

test.describe('SH-03 — Role-aware navigation', () => {
  const ALL_NAV_LABELS = [
    'Running processes', 'My Tasks', 'Business processes', 'DLQ', 'Webhooks',
    'Users', 'Groups', 'Tokens', 'Audit', 'Health', 'Metrics',
  ]

  test('TC-SH03-01: TASK_WORKER sees only My Tasks', async ({ page, request }) => {
    await loginAsRole(page, request, USER_TASK_WORKER.username, USER_TASK_WORKER.password)

    // Screen shows "My Tasks"
    await expect(page.getByRole('link', { name: 'My Tasks' })).toBeVisible()

    // REQ-945: a closed branch draws no link, so the branches are open before the reads below: an entry of a group
    // this role must not see would otherwise hide in a closed branch and the reads would pass either way.
    await openMenuGroups(page)

    // All other nav items must not be in the DOM
    const absent = ALL_NAV_LABELS.filter((l) => l !== 'My Tasks')
    for (const label of absent) {
      await expect(page.getByRole('link', { name: label })).not.toBeAttached()
    }

    await shot(page, 'SH03-01-task-worker-nav')
    // VERDICT: Screen shows only "My Tasks" nav link for TASK_WORKER role
  })

  test('TC-SH03-02: PLATFORM_ADMIN sees all 11 nav items', async ({ page, request }) => {
    await loginAsRole(page, request, USER_PLATFORM_ADMIN.username, USER_PLATFORM_ADMIN.password)

    // REQ-945: the entries of Company administration sit in branches, so the branches are open first.
    await openMenuGroups(page)

    // All 11 nav items must be visible
    for (const label of ALL_NAV_LABELS) {
      await expect(page.getByRole('link', { name: label })).toBeVisible()
    }

    // Exactly 11 nav links in the sidebar: the branches are open above, so every entry of the menu is drawn. The
    // grouping of Company administration (REQ-945) changes where an entry stands, not how many entries there are:
    // a branch is a button, and an entry is a link before and after the grouping.
    const navLinks = page.locator('aside nav a')
    await expect(navLinks).toHaveCount(11)

    await shot(page, 'SH03-02-platform-admin-nav')
    // VERDICT: Screen shows all 11 nav links for PLATFORM_ADMIN role
  })

  test('TC-SH03-03: PROCESS_DESIGNER sees Running processes and Business processes only', async ({ page, request }) => {
    await loginAsRole(page, request, USER_PROCESS_DESIGNER.username, USER_PROCESS_DESIGNER.password)

    // Visible items
    await expect(page.getByRole('link', { name: 'Running processes' })).toBeVisible()
    await expect(page.getByRole('link', { name: 'Business processes' })).toBeVisible()

    // REQ-945: a closed branch draws no link, so the branches are open before the reads below: an entry of a group
    // this role must not see would otherwise hide in a closed branch, and the count of the links would not see it.
    await openMenuGroups(page)

    // Items that must not appear
    const absent = ['My Tasks', 'DLQ', 'Webhooks', 'Users', 'Groups', 'Tokens', 'Audit', 'Health', 'Metrics']
    for (const label of absent) {
      await expect(page.getByRole('link', { name: label })).not.toBeAttached()
    }

    // Exactly 2 nav links
    const navLinks = page.locator('aside nav a')
    await expect(navLinks).toHaveCount(2)

    await shot(page, 'SH03-03-process-designer-nav')
    // VERDICT: Screen shows only "Running processes" and "Business processes" links for PROCESS_DESIGNER
  })
})

// ── SH-04: Active user indicator ─────────────────────────────────────────────

test.describe('SH-04 — Active user indicator', () => {
  test('TC-SH04-01: sidebar header shows display_name from JWT', async ({ page, request }) => {
    await loginAsRole(page, request, USER_PLATFORM_ADMIN.username, USER_PLATFORM_ADMIN.password)

    const displayName = page.getByTestId('user-display-name')
    await expect(displayName).toBeVisible()
    // The display name should be non-empty (populated from JWT)
    const text = await displayName.textContent()
    expect(text?.trim().length).toBeGreaterThan(0)

    await shot(page, 'SH04-01-user-display-name')
    // VERDICT: Screen shows user display name in data-testid=user-display-name after login
  })

  test('TC-SH04-02: sidebar header shows roles from JWT', async ({ page, request }) => {
    await loginAsRole(page, request, USER_PLATFORM_ADMIN.username, USER_PLATFORM_ADMIN.password)

    // REQ-957: the role line left the footer of the side nav; it is the line of the header of the
    // menu of the person, so the menu is opened first.
    await page.getByTestId('user-menu-trigger').click()
    const rolesEl = page.getByTestId('user-menu-roles')
    await expect(rolesEl).toBeVisible()
    // T-5104 (F6): the menu names the role in the language of the reader, not as the server's id.
    await expect(rolesEl).toContainText('Platform administrator')

    await shot(page, 'SH04-02-user-menu-roles')
    // VERDICT: Screen shows "Platform administrator" in data-testid=user-menu-roles after login
  })

  test('TC-SH04-03: logout triggers Keycloak end-session redirect', async ({ page, request }) => {
    await loginAsRole(page, request, USER_PLATFORM_ADMIN.username, USER_PLATFORM_ADMIN.password)
    await expect(page.getByTestId('user-menu-trigger')).toBeVisible()
    // REQ-957: Sign out is the last item of the menu of the person, so the menu is opened first.
    await page.getByTestId('user-menu-trigger').click()
    await expect(page.getByTestId('user-menu-sign-out')).toBeVisible()

    // Capture the end-session request before it completes
    const [logoutRequest] = await Promise.all([
      page.waitForRequest(
        (req) => req.url().includes('realms') && req.url().includes('openid-connect/logout'),
        { timeout: 10_000 },
      ),
      page.getByTestId('user-menu-sign-out').click(),
    ])

    // Assert the logout request targets Keycloak end-session endpoint
    expect(logoutRequest.url()).toContain('openid-connect/logout')

    await shot(page, 'SH04-03-after-logout-click')
    // VERDICT: Clicking logout navigates to Keycloak end-session endpoint
  })
})
