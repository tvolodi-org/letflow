// @vitest-environment jsdom
/**
 * T-3409 P1 — pin the PKCE the web login already sends.
 *
 * The login is a full-page REDIRECT (web/src/pages/LoginPage.tsx:112 →
 * `manager.signinRedirect(...)`), so the PKCE challenge has to travel in the
 * authorize URL's query string. `oidc-client-ts` 3.5.0 sends it by default
 * (`disablePKCE = false`), and the app's own settings builder
 * (web/src/auth/OidcManager.ts) asks for `response_type: 'code'` — so the app
 * needs no change. This test exists so that a settings change (a
 * `disablePKCE`, a lost `response_type: 'code'`) or a library change that
 * drops the challenge turns RED instead of silent.
 *
 * Nothing here mocks `oidc-client-ts`: a mock of the library would make the
 * assertion vacuous. The manager is the app's own (`getOidcManager` →
 * `buildOidcSettings`), and the URL is the real one the browser is sent to.
 *
 * The realm template the app's tenant realms carry is pinned on the product
 * side by test/letflow/keycloak_tenant_realm_template_v3_test.exs.
 */

import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import { OidcClient } from 'oidc-client-ts'

const { mockTenantConfig, tenantState } = vi.hoisted(() => ({
  mockTenantConfig: vi.fn(),
  tenantState: { cached: true },
}))

vi.mock('../tenantConfig', () => ({
  fetchTenantConfig: (...args: unknown[]) => mockTenantConfig(...args),
  isTenantConfigCached: () => tenantState.cached,
}))

import { getOidcManager, resetOidcManager } from '../OidcManager'

const REALM = 'qa-tenant'
const AUTHORITY = `https://idp.test/realms/${REALM}`
const CLIENT_ID = 'letflow-web'

/** A recorded call to the stubbed network layer. */
interface NetworkCall {
  url: string
  body: string | null
}

/**
 * Answers the one request oidc-client-ts makes: the token request (the app's
 * own metadata block pins every endpoint, so no discovery call is needed).
 * The network layer is stubbed as a global, not imported, so the library
 * under test keeps its own code path.
 */
function stubNetwork(tokenBody: Record<string, unknown> = {}): NetworkCall[] {
  const calls: NetworkCall[] = []
  const stub = vi.fn(async (input: unknown, init?: RequestInit) => {
    const url = String(input)
    const body = { access_token: 'at', token_type: 'Bearer', expires_in: 300, scope: 'profile', ...tokenBody }
    calls.push({ url, body: init && init.body ? String(init.body) : null })
    return new Response(JSON.stringify(body), {
      status: 200,
      headers: { 'Content-Type': 'application/json' },
    })
  })
  vi.stubGlobal('fetch', stub)
  return calls
}

/** BASE64URL(SHA-256(verifier)) — the RFC 7636 challenge. */
async function challengeOf(verifier: string): Promise<string> {
  const digest = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(verifier))
  return btoa(String.fromCharCode(...new Uint8Array(digest)))
    .replace(/\+/g, '-')
    .replace(/\//g, '_')
    .replace(/=+$/, '')
}

beforeEach(() => {
  mockTenantConfig.mockReset()
  mockTenantConfig.mockResolvedValue({ oidc_authority: AUTHORITY, client_id: CLIENT_ID })
  tenantState.cached = true
  resetOidcManager()
  localStorage.clear()
})

afterEach(() => {
  vi.unstubAllGlobals()
  resetOidcManager()
})

/**
 * The app's own client. `UserManager` has no `createSigninRequest` of its own
 * in oidc-client-ts 3.5.0 — it wraps exactly this client (`new OidcClient(settings)`),
 * and the settings are the manager's own, read from the tenant config.
 */
async function appClient(): Promise<OidcClient> {
  const manager = await getOidcManager()
  return new OidcClient(manager.settings)
}

describe('the web login sends PKCE', () => {
  it('PKCE-1: the authorize URL carries code_challenge and code_challenge_method=S256', async () => {
    stubNetwork()
    const client = await appClient()

    // The very call signinRedirect() makes, without the navigation.
    const request = await client.createSigninRequest({ request_type: 'si:r' })
    const url = new URL(request.url)

    expect(url.origin + url.pathname).toBe(`${AUTHORITY}/protocol/openid-connect/auth`)
    expect(url.searchParams.get('code_challenge_method')).toBe('S256')
    expect(url.searchParams.get('code_challenge')).toBeTruthy()
    // The challenge is the hash, never the verifier itself (RFC 7636 §4.2).
    expect(url.searchParams.get('code_challenge')).not.toBe(request.state.code_verifier)
  })

  it('PKCE-2: the challenge is the SHA-256 of the verifier the callback sends', async () => {
    stubNetwork()
    const client = await appClient()
    const request = await client.createSigninRequest({ request_type: 'si:r' })

    const verifier = request.state.code_verifier ?? ''
    expect(verifier).toBeTruthy()
    expect(await challengeOf(verifier)).toBe(
      new URL(request.url).searchParams.get('code_challenge'),
    )
  })

  it('PKCE-3: the verifier survives the redirect and reaches the token request', async () => {
    const calls = stubNetwork()
    const client = await appClient()
    const request = await client.createSigninRequest({ request_type: 'si:r' })
    const verifier = request.state.code_verifier ?? ''
    expect(verifier).toBeTruthy()

    // The callback: the state store (the one that outlives the full-page
    // navigation to the IdP) hands the verifier back to the token request.
    const callbackUrl = `https://app.example.test/auth/callback?code=the-code&state=${request.state.id}`
    await client.processSigninResponse(callbackUrl)

    const tokenCall = calls.find((call) => call.url.includes('/protocol/openid-connect/token'))
    expect(tokenCall).toBeDefined()
    expect(tokenCall?.body ?? '').toContain(`code_verifier=${verifier}`)
  })
})
