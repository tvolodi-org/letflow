/** Harness screens of the HR menu entry (T-4555, owner D-276 point 1): the side menu of the REAL AppShell with the
 *  HR module installed -- once for a caller who holds the HR permission (the entry shows) and once for a caller who
 *  does not (the entry is absent). Invented data only; the screen names a permission, never a role. */
import { lazy, Suspense, useEffect, type ReactElement } from 'react'
import { Route, Routes } from 'react-router-dom'
import { AuthContext, type AuthContextValue } from '@/auth/AuthContext'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import type { AccessState } from '@/auth/access/types'
import { BrandingProvider } from '@/theming/BrandingProvider'
import { LayoutPrefsProvider } from '@/hooks/useLayoutPrefs'
import type { UserSession } from '@/types/api'
import type { FixtureRoute, HarnessScreen } from '../types'
import { MENU_BASELINE } from '@/test-utils/menuBaseline'

// Lazy: the real shell pulls the OIDC manager, which reads `window` at import (the harness registry is imported in
// node-environment tests too).
const AppShell = lazy(() => import('@/components/layout/AppShell').then((m) => ({ default: m.AppShell })))

const AUTH = {
  session: { token: 'harness', display_name: 'Aigerim Sarsenova', tenant_id: 'harness-tenant', tenant_slug: 'demo', tenant_display_name: 'Demo Holding', tenant_type: 'production' } as unknown as UserSession,
  isAuthenticated: true,
  isLoading: false,
  loginSource: null,
  login: async () => undefined,
  logout: () => undefined,
  setSession: () => undefined,
  switchTenant: async () => 'ok',
  switchingToTenantSlug: null,
} as AuthContextValue

/** The caller holds the HR permission (the menu entry shows) or does not (the entry is absent). */
const withHr: AccessState = {
  status: 'ready',
  info: { roles: [], platform_tenant: false, permissions: ['TasksRead', 'MembershipsRead', 'MyAccessRead', 'MyModulesRead', 'HrAccess'] },
}
const withoutHr: AccessState = {
  status: 'ready',
  info: { roles: [], platform_tenant: false, permissions: ['TasksRead', 'MembershipsRead', 'MyAccessRead', 'MyModulesRead'] },
}

/** The answer of GET /me/menu for the HR module: the server filters by permission, so the fixture does too. */
function menuAnswer(held: boolean) {
  const items = held
    ? MENU_BASELINE.hr.map((n, i) => ({ key: `hr.item_${i}`, module: 'hr', order: (i + 1) * 10, route: n.to, permission: n.permission, label: { en: n.label, ru: n.label, kk: n.label } }))
    : []
  return { modules: ['hr'], groups: [], items }
}

function routesFor(held: boolean, failed = false): FixtureRoute[] {
  return [
    {
      match: (path, method) => path === '/api/v1/me/menu' && method === 'GET',
      reply: () => (failed ? { status: 500, body: { error: 'harness' } } : { status: 200, body: menuAnswer(held) }),
    },
    ...routes,
  ]
}

const routes: FixtureRoute[] = [
  { match: (path) => path === '/health', reply: () => ({ status: 200, body: { status: 'ok' } }) },
  { match: (path, method) => path === '/api/v1/me/modules' && method === 'GET', reply: () => ({ status: 200, body: { installed_modules: [{ module_id: 'hr', version: '0.1.0' }] } }) },
  { match: (path, method) => path === '/api/v1/me/preferences' && method === 'GET', reply: () => ({ status: 200, body: { preferences: {}, effective: {}, tenant_defaults: {} } }) },
  { match: (path, method) => path === '/api/v1/me/preferences' && method === 'PUT', reply: () => ({ status: 200, body: { preferences: {}, effective: {}, tenant_defaults: {} } }) },
  { match: (path) => path === '/api/v1/definitions/startable', reply: () => ({ status: 200, body: { items: [] } }) },
]

/** Under 900 px the shell collapses the side nav into a drawer that only the menu button of the top bar opens.
 *  The headless shot tool cannot click, so the fixture opens the drawer the way the user does: one click on
 *  that button, a moment after the shell has mounted (the shell closes the drawer on every navigation, its own
 *  mount effect included). At a wide width there is no drawer and the fixture does nothing. */
function OpenNarrowDrawer() {
  useEffect(() => {
    if (!window.matchMedia?.('(max-width: 900px)').matches) return
    const id = window.setTimeout(() => {
      document.querySelector<HTMLButtonElement>('[data-testid="topbar-menu"]')?.click()
    }, 50)
    return () => window.clearTimeout(id)
  }, [])
  return null
}

function page(access: AccessState): ReactElement {
  return (
    <AuthContext.Provider value={AUTH}>
      <BrandingProvider>
        <AccessStateProvider state={access}>
          <LayoutPrefsProvider>
            <Suspense fallback={null}>
              <Routes>
                <Route element={<AppShell />}>
                  <Route path="*" element={<><OpenNarrowDrawer /><div /></>} />
                </Route>
              </Routes>
            </Suspense>
          </LayoutPrefsProvider>
        </AccessStateProvider>
      </BrandingProvider>
    </AuthContext.Provider>
  )
}

export const hrNavScreens: HarnessScreen[] = [
  { name: 'hr-nav-with', routes: routesFor(true), render: () => page(withHr) },
  { name: 'hr-nav-without', routes: routesFor(false), render: () => page(withoutHr) },
  // T-4711: the answer of /me/menu failed: the shell says so and offers a retry.
  { name: 'hr-nav-failed', routes: routesFor(true, true), render: () => page(withHr) },
  // T-4711: /me/menu never answers: the shell shows the skeleton rows of the loading state.
  { name: 'hr-nav-loading', routes: [{ match: (path, method) => path === '/api/v1/me/menu' && method === 'GET', pending: true, reply: () => ({ status: 200, body: {} }) }, ...routes], render: () => page(withHr) },
]
