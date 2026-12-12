/** Harness fixtures of T-4490: the Module lifecycle screen with its install section (the flag off, so only install is
 *  there) and the first-login hint on the tenant dashboard of a tenant with no product module. Invented data only
 *  (D-261). Own file (one registry line). Both screens run inside the real shell. */
import { lazy, Suspense, useEffect, type ReactElement } from 'react'
import { Route, Routes } from 'react-router-dom'
import { AuthContext } from '@/auth/AuthContext'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import ModuleUninstallPage from '@/pages/admin/moduleLifecycle/ModuleUninstallPage'
import TenantDashboardPage from '@/pages/dashboard/TenantDashboardPage'
import type { FixtureRoute, HarnessScreen } from '../types'
import { NAV_ROLE_PERMISSIONS, STARTABLE_SAMPLE } from '../navRoleAccess'
import { AUTH as SHELL_AUTH, makeRoutes } from './layoutBase'

const AppShell = lazy(() => import('@/components/layout/AppShell').then((m) => ({ default: m.AppShell })))

const ACCESS = {
  status: 'ready' as const,
  info: { roles: [], platform_tenant: false, permissions: [...NAV_ROLE_PERMISSIONS.admin] },
}

const modulesOf = (ids: string[]): FixtureRoute => ({
  match: (p) => p === '/api/v1/me/modules',
  reply: () => ({
    status: 200,
    body: { installed_modules: ids.map((module_id) => ({ module_id, version: '1' })) },
  }),
})

// The tenant of a fresh registration: the base modules are there, the product ones are not.
const modulesRoute = modulesOf(['org', 'locations', 'catalog_items', 'codes'])

// T-4505: the tenant of the QA report — no module row at all, so nothing can be installed.
const emptyModulesRoute = modulesOf([])

const commonRoutes: FixtureRoute[] = [
  ...makeRoutes(null),
  { match: (p) => p === '/api/v1/definitions/startable', reply: () => ({ status: 200, body: STARTABLE_SAMPLE }) },
  { match: (p) => /^\/api\/v1\/(definitions|instances|tasks)$/.test(p), reply: () => ({ status: 200, body: { items: [], next_cursor: null, count: 0 } }) },
  { match: (p) => p === '/api/v1/dlq', reply: () => ({ status: 200, body: { items: [] } }) },
]

const routes: FixtureRoute[] = [modulesRoute, ...commonRoutes]

const shell = (child: ReactElement): ReactElement => (
  <AuthContext.Provider value={SHELL_AUTH}>
    <AccessStateProvider state={ACCESS}>
      <Suspense fallback={null}>
        <Routes>
          <Route element={<AppShell />}>
            <Route path="/*" element={child} />
          </Route>
        </Routes>
      </Suspense>
    </AccessStateProvider>
  </AuthContext.Provider>
)

// T-4505: the refusal state. The install POST answers 422 with a missing dependency; the dialog confirms itself once.
const refusedRoutes: FixtureRoute[] = [
  {
    match: (p) => p === '/api/v1/tenant/modules',
    reply: () => ({ status: 422, body: { detail: 'missing dependency: org' } }),
  },
  emptyModulesRoute,
  ...commonRoutes,
]

// T-4505: the success state. The install POST answers 201 and the list holds the new module afterwards.
function doneRoutes(): FixtureRoute[] {
  let installed = false
  return [
    {
      match: (p) => p === '/api/v1/tenant/modules',
      reply: () => {
        installed = true
        return { status: 201, body: { module_id: 'hr', status: 'active' } }
      },
    },
    {
      match: (p) => p === '/api/v1/me/modules',
      reply: () => ({
        status: 200,
        body: { installed_modules: installed ? [{ module_id: 'hr', version: '1' }] : [] },
      }),
    },
    ...commonRoutes,
  ]
}

function AutoConfirm({ children }: { children: ReactElement }): ReactElement {
  useEffect(() => {
    const id = window.setInterval(() => {
      const btn = document.querySelector<HTMLButtonElement>('[data-testid="confirm-dialog-confirm"]')
      if (btn) {
        btn.click()
        window.clearInterval(id)
      }
    }, 50)
    return () => window.clearInterval(id)
  }, [])
  return children
}

export const moduleInstallScreens: HarnessScreen[] = [
  { name: 'module-install', routes, render: () => shell(<ModuleUninstallPage />) },
  { name: 'module-install-dialog', routes, render: () => shell(<ModuleUninstallPage initialInstall="assets" />) },
  { name: 'module-install-refused', routes: refusedRoutes, render: () => shell(<AutoConfirm><ModuleUninstallPage initialInstall="hr" /></AutoConfirm>) },
  { name: 'module-install-done', routes: doneRoutes(), render: () => shell(<AutoConfirm><ModuleUninstallPage initialInstall="hr" /></AutoConfirm>) },
  { name: 'module-install-hint', routes, render: () => shell(<TenantDashboardPage />) },
]
