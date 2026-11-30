/** T-3410: the tenant switcher in the real authenticated shell: closed, menu open, redirect in
 *  flight (transition screen) and a redirect that did not start. Under 900 px the switcher lives
 *  in the drawer, so the harness opens it first. */
import { lazy, Suspense, useEffect } from 'react'
import { Route, Routes } from 'react-router-dom'
import { AuthContext, type AuthContextValue } from '@/auth/AuthContext'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import { BrandingProvider } from '@/theming/BrandingProvider'
import type { UserSession } from '@/types/api'
import type { FixtureRoute, HarnessScreen } from '../types'

const Shell = lazy(() => import('@/components/layout/AuthenticatedShellRoot').then(m => ({ default: m.AuthenticatedShellRoot })))

const AUTH: AuthContextValue = {
  session: { token: 'harness', display_name: 'Aigerim', loginSource: 'oidc', tenant_id: 'tid-a', tenant_slug: 'demo', tenant_display_name: 'Demo', tenant_type: 'test' } as UserSession,
  isAuthenticated: true, isLoading: false, loginSource: 'oidc',
  login: async () => undefined, logout: () => undefined, setSession: () => undefined,
  switchTenant: async () => 'error', switchingToTenantSlug: null,
}

const routes: FixtureRoute[] = [
  {
    match: p => p === '/api/v1/me/memberships',
    reply: () => ({ status: 200, body: { memberships: [
      { tenant_id: 'tid-a', tenant_slug: 'demo', tenant_display_name: 'Demo', display_label: null },
      { tenant_id: 'tid-b', tenant_slug: 'steppe-logistics', tenant_display_name: 'Steppe Logistics', display_label: null },
    ] } }),
  },
  { match: p => p === '/api/v1/me/preferences', reply: () => ({ status: 200, body: { preferences: {}, effective: {}, tenant_defaults: {} } }) },
  { match: () => true, reply: () => ({ status: 200, body: { items: [], next_cursor: null } }) },
]

/** Clicks each element in turn as soon as it exists. Under 900 px the sidebar is a drawer (class
 *  is-nav-open on .lf-app, as in navRoleShell): it is opened first so a narrow shot shows the menu. */
function Clicks({ selectors }: { selectors: string[] }) {
  useEffect(() => {
    let next = 0
    const timer = window.setInterval(() => {
      const app = document.querySelector('.lf-app')
      if (!app) return
      app.classList.add('is-nav-open')
      if (next >= selectors.length) return window.clearInterval(timer)
      const el = document.querySelector<HTMLElement>(selectors[next])
      if (!el) return
      next += 1
      el.click()
    }, 20)
    return () => window.clearInterval(timer)
  }, [selectors])
  return null
}

const TRIGGER = '[data-testid="tenant-switcher-trigger"]'
const OPTION = '[data-testid="tenant-switcher-option-steppe-logistics"]'
// Stable identities: a re-render must not restart the click sequence.
const NONE: string[] = []
const OPEN_MENU = [TRIGGER]
const PICK = [TRIGGER, OPTION]

function Frame({ clicks, switchingTo = null }: { clicks: string[]; switchingTo?: string | null }) {
  return <AuthContext.Provider value={{ ...AUTH, switchingToTenantSlug: switchingTo }}>
    <BrandingProvider>
      <AccessStateProvider state={{ status: 'ready', info: { roles: [], platform_tenant: false, user_id: 'harness', permissions: ['DefinitionsRead'] } }}>
        <Suspense fallback={null}><Routes>
          <Route element={<Shell />}><Route path="*" element={null} /></Route>
        </Routes></Suspense>
        <Clicks selectors={clicks} />
      </AccessStateProvider>
    </BrandingProvider>
  </AuthContext.Provider>
}

export const tenantSwitchScreens: HarnessScreen[] = [
  { name: 'tenant-switch-closed', routes, render: () => <Frame clicks={NONE} /> },
  { name: 'tenant-switch-menu', routes, render: () => <Frame clicks={OPEN_MENU} /> },
  { name: 'tenant-switch-redirecting', routes, render: () => <Frame clicks={NONE} switchingTo="steppe-logistics" /> },
  { name: 'tenant-switch-error', routes, render: () => <Frame clicks={PICK} /> },
]
