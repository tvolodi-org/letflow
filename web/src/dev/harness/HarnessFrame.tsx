/** T-5426: the real frame of the product (AppShell: side menu, top bar, content column) around a harness screen.
 *  The signed-in person and the access set here are those of the FRAME, a tenant administrator; a screen that
 *  brings its own `AuthContext` / `AccessStateProvider` overrides them for its page. The width of the column is
 *  the one the page declares (`PageTypeDeclaration`), as in the product: narrow only where the real page is. */
import { Outlet } from 'react-router-dom'
import { AuthContext, type AuthContextValue } from '@/auth/AuthContext'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import { accessState } from '@/auth/access/fixtures'
import { AppShell } from '@/components/layout/AppShell'
import type { UserSession } from '@/types/api'

const AUTH = {
  session: {
    token: 'harness',
    tenant_id: 'harness-tenant',
    display_name: 'Aigerim Sarsenova',
    tenant_slug: 'demo',
    tenant_display_name: 'Demo company',
    tenant_type: 'production',
    loginSource: null,
  } as unknown as UserSession,
  isAuthenticated: true,
  isLoading: false,
  loginSource: null,
  login: async () => undefined,
  logout: () => undefined,
  setSession: () => undefined,
  switchTenant: async () => 'ok',
  switchingToTenantSlug: null,
} as unknown as AuthContextValue

export function HarnessFrame() {
  return (
    <AuthContext.Provider value={AUTH}>
      <AccessStateProvider state={accessState('tenantAdmin')}>
        <AppShell />
      </AccessStateProvider>
    </AuthContext.Provider>
  )
}

/** localStorage key: '1' draws a screen in the plain page column instead of the frame. Set by the Playwright config
 *  only: the browser specs test a page at a window width of their own, without the side menu taking part of it. */
export const BARE_FRAME_KEY = 'lf.harness.bare'

export function BareColumn() {
  return (
    <div className="lf-main">
      <main className="lf-content">
        <Outlet />
      </main>
    </div>
  )
}
