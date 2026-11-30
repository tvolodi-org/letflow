/**
 * T-3410 — no login iframe. The identity provider and the API are STUBS (page.route), so the spec
 * needs only the web dev server (playwright.config.ts starts it).
 *
 *  E2E-01  the tenant switch is a full-page redirect to the TARGET realm (no prompt=none) that
 *          returns to the page the user was on.
 *  E2E-02  an expired session (the refresh token is refused) sends the user to the login by a
 *          full-page redirect and back to the same page, with the "session expired" notice.
 *  E2E-03  without any refresh token the renewal goes to the login by redirect as well.
 *
 * In all three no child frame is ever attached. `expires_in: 70` makes the renewal due 10 s after
 * sign-in (oidc-client-ts raises accessTokenExpiring 60 s before expiry).
 */
import { test, expect, type Page } from '@playwright/test'

const IDP = 'http://idp.test/realms'
const RETURN_PATH = '/tasks'

interface Idp {
  authorize: URL[]
  grants: { realm: string; type: string }[]
  childFrames: number
  refreshRefused: boolean
  withRefreshToken: boolean
}

const b64 = (o: unknown) => Buffer.from(JSON.stringify(o)).toString('base64url')

async function installStubs(page: Page): Promise<Idp> {
  const idp: Idp = { authorize: [], grants: [], childFrames: 0, refreshRefused: false, withRefreshToken: true }
  let issued = 0

  page.on('frameattached', () => {
    idp.childFrames += 1
  })
  // Only the API: the glob **/api/** would also swallow the dev server's /src/api/*.ts modules.
  await page.route(url => url.pathname.startsWith('/api/'), r => {
    const path = new URL(r.request().url()).pathname
    if (path.endsWith('/me/access')) {
      return r.fulfill({ json: { roles: [], permissions: [], platform_tenant: false } })
    }
    if (path.endsWith('/me/memberships')) {
      return r.fulfill({
        json: {
          memberships: ['a', 'b'].map(x => ({
            tenant_id: `tid-${x}`,
            tenant_slug: `tenant-${x}`,
            tenant_display_name: `Tenant ${x.toUpperCase()}`,
            display_label: null,
          })),
        },
      })
    }
    return r.fulfill({ json: {} })
  })
  // Registered after the catch-all, so it wins.
  await page.route(url => url.pathname.endsWith('/tenant-config'), r => {
    const realm = new URL(r.request().url()).searchParams.get('realm') ?? 'tenant-a'
    return r.fulfill({ json: { oidc_authority: `${IDP}/${realm}`, client_id: 'letflow-web' } })
  })
  await page.route(`${IDP}/*/protocol/openid-connect/auth*`, r => {
    const url = new URL(r.request().url())
    idp.authorize.push(url)
    const back = new URL(url.searchParams.get('redirect_uri') ?? '')
    back.searchParams.set('code', `c${idp.authorize.length}`)
    back.searchParams.set('state', url.searchParams.get('state') ?? '')
    return r.fulfill({ status: 302, headers: { Location: back.toString() } })
  })
  await page.route(`${IDP}/*/protocol/openid-connect/token`, r => {
    const realm = new URL(r.request().url()).pathname.split('/')[2]
    const type = new URLSearchParams(r.request().postData() ?? '').get('grant_type') ?? '?'
    idp.grants.push({ realm, type })
    const cors = { 'Access-Control-Allow-Origin': '*' }
    if (type === 'refresh_token' && idp.refreshRefused) {
      return r.fulfill({ status: 400, headers: cors, json: { error: 'invalid_grant' } })
    }
    issued += 1
    const jwt = `${b64({ alg: 'none' })}.${b64({ sub: 'u1', roles: ['TENANT_ADMIN'], n: issued })}.sig`
    return r.fulfill({
      headers: cors,
      json: {
        access_token: jwt,
        // the library decodes an id_token for the `openid` scope
        id_token: jwt,
        token_type: 'Bearer',
        expires_in: 70,
        ...(idp.withRefreshToken ? { refresh_token: `r${issued}` } : {}),
      },
    })
  })
  return idp
}

async function signIn(page: Page): Promise<void> {
  await page.goto(`${RETURN_PATH}?realm=tenant-a`)
  await expect(page.locator('#main-content')).toBeVisible({ timeout: 20_000 })
}

const types = (idp: Idp) => idp.grants.map(g => g.type)

/** The same full-page request may be issued twice (provider and route guard), so the checks
 *  below never count authorize requests; they check every one of them. */
function expectNoSilentRequest(idp: Idp): void {
  expect(idp.authorize.map(u => u.searchParams.get('prompt')).filter(Boolean)).toEqual([])
  expect(idp.childFrames).toBe(0)
}

test.describe('T-3410 no login iframe', () => {
  test('E2E-01: the tenant switch redirects to the target realm and returns to the same page', async ({ page }) => {
    const idp = await installStubs(page)
    await signIn(page)
    expect(idp.grants.map(g => g.realm)).toEqual(['tenant-a'])

    await page.getByTestId('tenant-switcher-trigger').click()
    await page.getByTestId('tenant-switcher-option-tenant-b').click()

    await expect.poll(() => idp.grants.map(g => g.realm), { timeout: 20_000 }).toEqual(['tenant-a', 'tenant-b'])
    await expect(page.locator('#main-content')).toBeVisible({ timeout: 20_000 })
    const target = idp.authorize[idp.authorize.length - 1]
    expect(target.pathname).toBe('/realms/tenant-b/protocol/openid-connect/auth')
    expect(new URL(target.searchParams.get('redirect_uri') ?? '').searchParams.get('realm')).toBe('tenant-b')
    await expect.poll(() => new URL(page.url()).pathname).toBe(RETURN_PATH)
    expect(new URL(page.url()).searchParams.get('realm')).toBeNull()
    expectNoSilentRequest(idp)
  })

  test('E2E-02: a refused refresh token redirects to the login and back, with the notice', async ({ page }) => {
    test.setTimeout(90_000)
    const idp = await installStubs(page)
    idp.refreshRefused = true
    await signIn(page)

    await expect.poll(() => types(idp), { timeout: 30_000, intervals: [500] }).toContain('refresh_token')
    idp.refreshRefused = false
    await expect.poll(() => types(idp).slice(0, 3), { timeout: 30_000, intervals: [500] })
      .toEqual(['authorization_code', 'refresh_token', 'authorization_code'])
    await expect(page.locator('#main-content')).toBeVisible({ timeout: 20_000 })

    await expect.poll(() => new URL(page.url()).pathname).toBe(RETURN_PATH)
    await expect(page.getByTestId('session-notice')).toBeVisible()
    expectNoSilentRequest(idp)
  })

  test('E2E-03: without a refresh token the renewal is a redirect to the login', async ({ page }) => {
    test.setTimeout(90_000)
    const idp = await installStubs(page)
    idp.withRefreshToken = false
    await signIn(page)
    idp.withRefreshToken = true

    await expect.poll(() => types(idp).slice(0, 2), { timeout: 30_000, intervals: [500] })
      .toEqual(['authorization_code', 'authorization_code'])
    await expect(page.locator('#main-content')).toBeVisible({ timeout: 20_000 })

    await expect.poll(() => new URL(page.url()).pathname).toBe(RETURN_PATH)
    expectNoSilentRequest(idp)
  })
})
