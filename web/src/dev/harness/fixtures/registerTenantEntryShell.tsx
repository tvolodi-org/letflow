/** The shell of the register-tenant harness screens (T-3403): the real AppShell and the real route tree, on the
 *  platform tenant, so the side nav shows the Platform group. Its own file because it must be imported lazily: the
 *  shell's import chain reads `window` at import (the OIDC manager), and the harness registry is imported by
 *  node-environment tests. */
import { useEffect } from 'react'
import { useRoutes } from 'react-router-dom'
import { AuthContext, type AuthContextValue } from '@/auth/AuthContext'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import type { AccessState } from '@/auth/access/types'
import { AppShell } from '@/components/layout/AppShell'
import { appRoutes } from '@/router'

const auth = {
  session: { tenant_id: 'harness-tenant', token: 't', display_name: 'Dauren Omarov', loginSource: null, tenant_slug: 'platform', tenant_display_name: 'Platform', tenant_type: 'production' },
  isAuthenticated: true,
  isLoading: false,
  loginSource: null,
  login: async () => undefined,
  logout: () => undefined,
  setSession: () => undefined,
  switchTenant: async () => 'ok',
  switchingToTenantSlug: null,
} as unknown as AuthContextValue

/** A platform administrator with the atoms these screens need. The list is short on purpose: the shot shows the
 *  Platform group of the menu, and the whole group has to be visible in one window. */
const ACCESS: AccessState = {
  status: 'ready',
  info: {
    roles: [],
    platform_tenant: true,
    permissions: ['InstancesRead', 'InstancesStart', 'TasksRead', 'TenantsManage'],
  },
}

/** Under 900 px the side nav is a drawer: open it, or the shot shows no menu at all. The class is set on the
 *  element (the shell closes the drawer on its first navigation effect). */
function useOpenDrawerWhenNarrow() {
  useEffect(() => {
    if (!window.matchMedia?.('(max-width: 900px)').matches) return
    document.querySelector('.lf-app')?.classList.add('is-nav-open')
  }, [])
}

export function RegisterTenantEntryShell({ screen, at }: { screen: string; at: string }) {
  useOpenDrawerWhenNarrow()
  const children = appRoutes.find((r) => r.path === '/')?.children ?? []
  const routes = useRoutes([{ element: <AppShell />, children }], `/__harness/${screen}${at}`)
  return (
    <AuthContext.Provider value={auth}>
      <AccessStateProvider state={ACCESS}>
        {routes}
      </AccessStateProvider>
    </AuthContext.Provider>
  )
}
