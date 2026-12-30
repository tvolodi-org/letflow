/** Harness fixtures of the runtime environment banner (T-1494): default text, custom label, 40-character label,
 *  and the empty label (no banner). The tenant config answer carries `env_label` (or not). */
import { lazy, Suspense, useEffect, useState } from 'react'
import { Route, Routes } from 'react-router-dom'
import { AuthContext, type AuthContextValue } from '@/auth/AuthContext'
import { fetchTenantConfig, resetTenantConfigCache } from '@/auth/tenantConfig'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import { accessState } from '@/auth/access/fixtures'
import type { UserSession } from '@/types/api'
import type { FixtureRoute, HarnessScreen } from '../types'
import { FRAME_ROUTES } from '../frameRoutes'

// Lazy: AppShell's import chain reads `window` at load, and the build test imports the registry under node.
const AppShell = lazy(() => import('@/components/layout/AppShell').then((m) => ({ default: m.AppShell })))

const AUTH = {
  session: { token: 'harness', tenant_id: 'harness-tenant', tenant_type: 'test' } as unknown as UserSession,
  isAuthenticated: true,
} as unknown as AuthContextValue

function bannerScreen(name: string, label: string | undefined): HarnessScreen {
  const routes: FixtureRoute[] = [
    {
      match: (path) => path === '/api/tenant-config',
      reply: () => ({
        status: 200,
        body: label === undefined ? { oidc_authority: 'a', client_id: 'c' } : { oidc_authority: 'a', client_id: 'c', env_label: label },
      }),
    },
  ]
  function Screen() {
    const [ready, setReady] = useState(false)
    useEffect(() => {
      resetTenantConfigCache()
      void fetchTenantConfig('harness').then(() => setReady(true))
    }, [])
    return (
      <AuthContext.Provider value={AUTH}>
        <AccessStateProvider state={accessState('tenantAdmin')}>
          {/* The shell draws the banner itself; it is mounted once the tenant config is here. */}
          {ready ? (
            <Suspense fallback={null}>
              <Routes>
                <Route element={<AppShell />}>
                  <Route path="*" element={null} />
                </Route>
              </Routes>
            </Suspense>
          ) : null}
        </AccessStateProvider>
      </AuthContext.Provider>
    )
  }
  return { name, routes: [...routes, ...FRAME_ROUTES], frame: 'own', render: () => <Screen /> }
}

export const envBannerScreens: HarnessScreen[] = [
  bannerScreen('env-banner-default', undefined),
  bannerScreen('env-banner-custom', 'DEMO SANDBOX'),
  bannerScreen('env-banner-long', 'PARTNER PREVIEW ENVIRONMENT - NOT FOR LIVE'.slice(0, 40)),
  bannerScreen('env-banner-empty', ''),
]
