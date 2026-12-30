/** T-5426: the real frame of the product (AppShell: side menu, top bar, content column) around a harness screen.
 *  The signed-in person and the access set here are those of the FRAME, a tenant administrator; a screen that
 *  brings its own `AuthContext` / `AccessStateProvider` overrides them for its page. The width of the column is
 *  the one the page declares (`PageTypeDeclaration`), as in the product: narrow only where the real page is. */
import { useMemo, useState } from 'react'
import { Outlet } from 'react-router-dom'
import { AuthContext, type AuthContextValue } from '@/auth/AuthContext'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import { accessState } from '@/auth/access/fixtures'
import { AppShell } from '@/components/layout/AppShell'
import { PageTypeProvider, type PageType } from '@/components/layout/pageType'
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

/** The page column without the side menu and top bar. Its width follows `PageTypeDeclaration` by the rule of
 *  AppShell (an undeclared page is `data`, the full width). */
export function BareColumn() {
  const [declared, setDeclared] = useState<PageType | undefined>(undefined)
  const value = useMemo(() => ({ type: declared, setType: setDeclared }), [declared])
  const type = declared ?? 'data'
  const width = type === 'data' ? ' lf-content--fluid' : type === 'reading' ? ' lf-content--reading' : ''
  return (
    <div className="lf-main">
      <PageTypeProvider value={value}>
        <main className={`lf-content${width}`}>
          <Outlet />
        </main>
      </PageTypeProvider>
    </div>
  )
}
