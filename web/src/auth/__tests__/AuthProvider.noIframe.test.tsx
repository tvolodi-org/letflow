// @vitest-environment jsdom
/**
 * T-3410: no login iframe. Renewal uses the refresh token only; when there is none, or it
 * fails for good, the user is sent to the login by a full-page redirect that carries the
 * return path. Uses a REAL oidc-client-ts UserManager built by buildOidcSettings and a fake
 * clock; only the token endpoint (fetch) and the navigation itself are faked.
 *
 * NI-01: no refresh token -> redirect with the return path, no iframe, signed out.
 * NI-02: refused refresh token -> one grant, redirect with the return path, no iframe.
 * NI-03: a transient failure that never ends -> redirect once the token is long expired.
 * NI-04: the same while the browser is offline -> no redirect (nothing to navigate to).
 * NI-05: the library settings themselves cannot open an iframe.
 * NI-06: no source file calls an iframe-based oidc-client-ts API.
 */
import { readdirSync, readFileSync, statSync } from 'node:fs'
import { join } from 'node:path'
import { act, cleanup, render } from '@testing-library/react'
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { User, UserManager } from 'oidc-client-ts'

const { mockSetToken, mockClearToken, holder } = vi.hoisted(() => ({
  mockSetToken: vi.fn(),
  mockClearToken: vi.fn(),
  holder: { manager: null as unknown },
}))

vi.mock('@/api/client', () => ({
  clearToken: mockClearToken,
  setToken: mockSetToken,
  tryRestoreE2eSession: vi.fn(() => ({ token: 'a1', display_name: 'U' })),
}))

vi.mock('../OidcManager', async importOriginal => {
  const actual = await importOriginal<typeof import('../OidcManager')>()
  return { ...actual, getOidcManager: vi.fn(async () => holder.manager) }
})

import { AuthProvider } from '../AuthProvider'
import { AuthContext, type AuthContextValue } from '../AuthContext'
import { buildOidcSettings } from '../OidcManager'

const AUTHORITY = 'http://idp.test/realms/r'
const NOW_S = 1_800_000_000
const RETURN_PATH = '/tasks?tab=mine'

const refused = () =>
  new Response('{"error":"invalid_grant"}', {
    status: 400,
    headers: { 'Content-Type': 'application/json' },
  })

async function setup(refreshToken: string | undefined, fetchImpl: (url: string) => Promise<Response>) {
  vi.useFakeTimers({
    toFake: ['setTimeout', 'clearTimeout', 'setInterval', 'clearInterval', 'Date'],
  })
  vi.setSystemTime(NOW_S * 1000)
  const fetchMock = vi.fn(fetchImpl)
  vi.stubGlobal('fetch', fetchMock)
  const manager = new UserManager(buildOidcSettings(AUTHORITY, 'letflow-web'))
  const redirect = vi.spyOn(manager, 'signinRedirect').mockResolvedValue(undefined)
  holder.manager = manager
  const user = new User({
    access_token: 'a1',
    token_type: 'Bearer',
    refresh_token: refreshToken,
    expires_at: NOW_S + 300,
    profile: {} as never,
  })
  await manager.storeUser(user)
  manager.events.load(user)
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
  await advance(0)
  const tokenCalls = () => fetchMock.mock.calls.filter(([u]) => String(u).endsWith('/token'))
  return { manager, redirect, tokenCalls, session: () => ctx!.session }
}

async function advance(ms: number) {
  await act(async () => {
    await vi.advanceTimersByTimeAsync(ms)
  })
}

beforeEach(() => {
  sessionStorage.clear()
  window.history.pushState({}, '', RETURN_PATH)
})

afterEach(() => {
  cleanup()
  vi.clearAllMocks()
  vi.restoreAllMocks()
  vi.useRealTimers()
  vi.unstubAllGlobals()
  sessionStorage.clear()
  window.history.pushState({}, '', '/')
})

describe('renewal: refresh token only, else the login by redirect', () => {
  it('NI-01: without a refresh token the user is redirected to the login, with no iframe', async () => {
    const t = await setup(undefined, async () => refused())

    await advance(299_000)

    expect(document.querySelector('iframe')).toBeNull()
    expect(t.tokenCalls()).toHaveLength(0)
    expect(t.redirect).toHaveBeenCalledTimes(1)
    expect(t.redirect.mock.calls[0][0]).toEqual({ state: RETURN_PATH })
    expect(t.session()).toBeNull()
    expect(mockClearToken).toHaveBeenCalled()
  })

  it('NI-02: a refused refresh token redirects to the login after one grant, with no iframe', async () => {
    const t = await setup('r1', async () => refused())

    await advance(299_000)
    await advance(120_000)

    expect(document.querySelector('iframe')).toBeNull()
    expect(t.tokenCalls()).toHaveLength(1)
    expect(t.redirect).toHaveBeenCalledTimes(1)
    expect(t.redirect.mock.calls[0][0]).toEqual({ state: RETURN_PATH })
    expect(t.session()).toBeNull()
    expect(sessionStorage.getItem('bpm_session_notice')).toBe('expired')
    expect(mockSetToken).not.toHaveBeenCalled()
  })

  it('NI-03: transient failures are retried, then redirect once the token is long expired', async () => {
    const t = await setup('r1', async () => new Response('oops', { status: 500 }))

    await advance(500_000) // expired at 300 s, still inside the 5 min grace
    expect(t.redirect).not.toHaveBeenCalled()
    expect(t.session()).not.toBeNull()

    await advance(200_000)
    expect(t.redirect).toHaveBeenCalledTimes(1)
    expect(t.session()).toBeNull()
    expect(document.querySelector('iframe')).toBeNull()
  })

  it('NI-04: offline, the give-up does not navigate; the credential is kept for the return', async () => {
    vi.spyOn(window.navigator, 'onLine', 'get').mockReturnValue(false)
    const t = await setup('r1', async () => {
      throw new TypeError('Failed to fetch')
    })

    await advance(900_000)

    expect(t.redirect).not.toHaveBeenCalled()
    expect(t.session()).not.toBeNull()
    expect((await t.manager.getUser())?.refresh_token).toBe('r1')
  })
})

describe('no iframe anywhere', () => {
  it('NI-05: the manager settings refuse the iframe flow when there is no refresh token', async () => {
    const manager = new UserManager(buildOidcSettings(AUTHORITY, 'letflow-web'))
    await expect(manager.signinSilent()).rejects.toThrow('No silent_redirect_uri configured')
    expect(document.querySelector('iframe')).toBeNull()
  })

  it('NI-06: no source file calls an iframe-based sign-in API', () => {
    const root = join(__dirname, '..', '..')
    const walk = (dir: string): string[] =>
      readdirSync(dir).flatMap(name => {
        const path = join(dir, name)
        if (statSync(path).isDirectory()) return name === '__tests__' ? [] : walk(path)
        return /\.tsx?$/.test(name) && !/\.(test|spec)\.tsx?$/.test(name) ? [path] : []
      })
    const files = walk(root)
    expect(files.length).toBeGreaterThan(100)
    const bad = files.filter(f =>
      /signinSilentCallback|startSilentRenew|querySessionStatus|forceIframeAuth|monitorSession/.test(
        readFileSync(f, 'utf8'),
      ),
    )
    expect(bad).toEqual([])
  })
})
