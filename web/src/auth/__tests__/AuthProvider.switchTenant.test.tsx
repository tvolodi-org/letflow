// @vitest-environment jsdom
/**
 * T-3410 (replaces the REQ-384 silent-switch tests): the in-app tenant switch is a full-page
 * signinRedirect to the TARGET tenant's realm that keeps the return path. There is no silent
 * (iframe) attempt and nothing of the old tenant is reused: the browser loads a new page.
 *
 * SW-01: redirects through the target realm's manager, `?realm=<target>` + return path
 *        (a stale `realm` query parameter is dropped from it).
 * SW-02: the transition placeholder is on while the browser leaves; if the page is shown
 *        again (back button from the identity provider) it goes away, session unchanged.
 * SW-03: tenant-config of the target unreadable -> 'error', NO redirect (never the default
 *        realm), and the next try reads it again.
 * SW-04: the redirect cannot start -> 'error', session and token untouched.
 */
import { act, cleanup, render } from '@testing-library/react'
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { UserManager } from 'oidc-client-ts'

const { mockGet, mockSetToken, mockClearToken } = vi.hoisted(() => ({
  mockGet: vi.fn(),
  mockSetToken: vi.fn(),
  mockClearToken: vi.fn(),
}))

vi.mock('@/api/client', () => ({
  client: { get: mockGet },
  clearToken: mockClearToken,
  setToken: mockSetToken,
  tryRestoreE2eSession: vi.fn(() => ({
    token: 'tok-a',
    display_name: 'Alice',
    tenant_slug: 'tenant-a',
    tenant_id: 'tid-a',
  })),
}))

vi.mock('../OidcManager', async importOriginal => {
  const actual = await importOriginal<typeof import('../OidcManager')>()
  return {
    ...actual,
    getOidcManager: vi.fn(async () => ({
      events: { addAccessTokenExpiring: vi.fn(), removeAccessTokenExpiring: vi.fn() },
    })),
  }
})

import { AuthProvider } from '../AuthProvider'
import { AuthContext, type AuthContextValue } from '../AuthContext'

const configFor = (slug: string) => ({
  oidc_authority: `http://idp.test/realms/${slug}`,
  client_id: 'letflow-web',
})

function renderProvider() {
  let ctx: AuthContextValue | undefined
  render(
    <QueryClientProvider client={new QueryClient()}>
      <AuthProvider>
        <AuthContext.Consumer>
          {v => {
            ctx = v
            return null
          }}
        </AuthContext.Consumer>
      </AuthProvider>
    </QueryClientProvider>,
  )
  return () => ctx!
}

beforeEach(() => {
  sessionStorage.setItem('bpm_realm_slug', 'tenant-a')
  window.history.pushState({}, '', '/definitions?realm=tenant-a&q=x')
  mockGet.mockImplementation(async (_path: string, params: { realm: string }) =>
    configFor(params.realm),
  )
})

afterEach(() => {
  cleanup()
  vi.clearAllMocks()
  vi.restoreAllMocks()
  sessionStorage.clear()
  window.history.pushState({}, '', '/')
})

describe('AuthProvider.switchTenant: a full-page redirect to the target realm', () => {
  it('SW-01/02: redirects to the target realm with the return path and never signs in silently', async () => {
    let pageShownAgain!: () => void
    const used: string[] = []
    const redirect = vi.spyOn(UserManager.prototype, 'signinRedirect').mockImplementation(function (
      this: UserManager,
    ) {
      used.push(this.settings.authority)
      return new Promise<void>(resolve => {
        pageShownAgain = resolve
      })
    })
    const silent = vi.spyOn(UserManager.prototype, 'signinSilent')
    const get = renderProvider()

    let outcome!: Promise<string>
    await act(async () => {
      outcome = get().switchTenant('tenant-b')
    })

    expect(used).toEqual(['http://idp.test/realms/tenant-b'])
    expect(redirect.mock.calls[0][0]).toEqual({
      redirect_uri: `${window.location.origin}/auth/callback?realm=tenant-b`,
      state: '/definitions?q=x',
    })
    expect(silent).not.toHaveBeenCalled()
    expect(get().switchingToTenantSlug).toBe('tenant-b')

    await act(async () => {
      pageShownAgain()
      expect(await outcome).toBe('ok')
    })
    expect(get().switchingToTenantSlug).toBeNull()
    expect(get().session?.tenant_id).toBe('tid-a')
    expect(mockSetToken).not.toHaveBeenCalled()
    expect(mockClearToken).not.toHaveBeenCalled()
  })

  it('SW-03: an unreadable tenant config is an error, not a redirect to the default realm', async () => {
    const redirect = vi
      .spyOn(UserManager.prototype, 'signinRedirect')
      .mockResolvedValue(undefined)
    mockGet.mockRejectedValueOnce(new Error('503'))
    const get = renderProvider()

    await act(async () => {
      expect(await get().switchTenant('tenant-c')).toBe('error')
    })
    expect(redirect).not.toHaveBeenCalled()
    expect(get().switchingToTenantSlug).toBeNull()
    expect(get().session?.tenant_id).toBe('tid-a')

    await act(async () => {
      expect(await get().switchTenant('tenant-c')).toBe('ok')
    })
    expect(redirect).toHaveBeenCalledTimes(1)
  })

  it('SW-04: a redirect that cannot start leaves the current session as it was', async () => {
    vi.spyOn(UserManager.prototype, 'signinRedirect').mockRejectedValue(new Error('no crypto'))
    const get = renderProvider()

    await act(async () => {
      expect(await get().switchTenant('tenant-d')).toBe('error')
    })
    expect(get().switchingToTenantSlug).toBeNull()
    expect(get().session?.tenant_id).toBe('tid-a')
    expect(mockSetToken).not.toHaveBeenCalled()
    expect(mockClearToken).not.toHaveBeenCalled()
  })
})
