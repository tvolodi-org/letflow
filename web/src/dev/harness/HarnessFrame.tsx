/** T-5426: the real frame of the product (AppShell: side menu, top bar, content column) around a harness screen.
 *  The signed-in person and the access set here are those of the FRAME, a tenant administrator; a screen that
 *  brings its own `AuthContext` / `AccessStateProvider` overrides them for its page. The width of the column is
 *  the one the page declares (`PageTypeDeclaration`), as in the product: narrow only where the real page is. */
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
