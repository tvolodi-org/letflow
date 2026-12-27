/** Harness screen of the foot of the side menu (T-5104, F6): the real AppShell with a built-in role in the
 *  access answer, so the footer names the role in the language of the reader. The role comes from the access
 *  fixture: a role name may not be written outside web/src/auth/access (the no-role-literals guard).
 *  Invented data only; the screen names a permission, never a role.
 *  REQ-957: the role line is the line of the header of the menu of the person, so the second screen of this
 *  file opens that menu (the screenshot matrix of the change shows it open). */
import { lazy, Suspense, type ReactElement } from 'react'
import { Route, Routes } from 'react-router-dom'
import { AuthContext, type AuthContextValue } from '@/auth/AuthContext'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import { ACCESS_FIXTURES } from '@/auth/access/fixtures'
import type { AccessState } from '@/auth/access/types'
import { BrandingProvider } from '@/theming/BrandingProvider'
import { LayoutPrefsProvider } from '@/hooks/useLayoutPrefs'
import type { UserSession } from '@/types/api'
import type { FixtureRoute, HarnessScreen } from '../types'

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

const ACCESS: AccessState = { status: 'ready', info: ACCESS_FIXTURES.tenantAdmin }

const routes: FixtureRoute[] = [
  { match: (path) => path === '/health', reply: () => ({ status: 200, body: { status: 'ok' } }) },
  { match: (path) => path === '/api/v1/me/modules', reply: () => ({ status: 200, body: { installed_modules: [] } }) },
  { match: (path) => path === '/api/v1/me/menu', reply: () => ({ status: 200, body: { modules: [], items: [] } }) },
  { match: (path) => path === '/api/v1/me/preferences', reply: () => ({ status: 200, body: { preferences: {}, effective: {}, tenant_defaults: {} } }) },
  { match: (path) => path === '/api/v1/definitions/startable', reply: () => ({ status: 200, body: { items: [] } }) },
]

function page(collapsed = false, menuOpen = false): ReactElement {
  if (collapsed) {
    // The rail (REQ-957): the footer of the collapsed side nav holds the avatar button of the menu.
    try {
      localStorage.setItem(
        'lf.prefs.ui.layout.v1.harness-tenant',
        JSON.stringify({ v: 1, shell: { sidenav: { collapsed: true } }, screens: {} }),
      )
    } catch {
      // storage blocked: the screen draws the expanded rail
    }
  }
  return (
    <AuthContext.Provider value={AUTH}>
      <BrandingProvider>
        <AccessStateProvider state={ACCESS}>
          <LayoutPrefsProvider>
            <Suspense fallback={null}>
              <Routes>
                <Route element={<AppShell userMenuOpen={menuOpen} />}>
                  <Route path="*" element={<div />} />
                </Route>
              </Routes>
            </Suspense>
          </LayoutPrefsProvider>
        </AccessStateProvider>
      </BrandingProvider>
    </AuthContext.Provider>
  )
}

export const shellFooterRoleScreens: HarnessScreen[] = [
  { name: 'shell-footer-role', routes, render: () => page() },
  { name: 'shell-user-menu-open', routes, render: () => page(false, true) },
  { name: 'shell-user-menu-rail', routes, render: () => page(true) },
]
