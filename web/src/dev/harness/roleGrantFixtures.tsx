/** Harness screens of the "Roles and permissions" card (T-4555, owner D-276 point 1). `default` = the stored grants of
 *  the first role, `empty` = no grant, `error` = load error with retry; `role-grant-missing` = the route answers 404,
 *  `role-grant-loading` = the read never answers (the card shows its loading state), `role-grant-loaderror` = the read
 *  fails (the card shows its load-error banner with the retry), `role-grant-saving` / `role-grant-saveerror` /
 *  `role-grant-saved` = the states of the save. */
import { useEffect, useRef } from 'react'
import { AuthContext, type AuthContextValue } from '@/auth/AuthContext'
import { STOREKEEPER_ROLE, TASK_WORKER_ROLE } from '@/auth/access'
import RolePermissionsCard from '@/pages/admin/RolePermissionsCard'
import type { HarnessScreen } from './types'

const AUTH = {
  session: { tenant_id: 'harness-tenant' },
  isAuthenticated: true,
} as unknown as AuthContextValue

const card = (
  <AuthContext.Provider value={AUTH}>
    <div style={{ padding: 'var(--space-6)' }}>
      <RolePermissionsCard />
    </div>
  </AuthContext.Provider>
)

const isGrants = (p: string) => p === '/api/v1/tenant/role-grants'
const body = (roles: Record<string, string[]>) => ({
  roles,
  grantable: {
    [STOREKEEPER_ROLE]: ['AssetsRead', 'AssetsPost'],
    [TASK_WORKER_ROLE]: ['HrAccess'],
  },
})

/** Clicks the HR box of the storekeeper role and then Save once the card has drawn. */
function Driver() {
  const ref = useRef<HTMLDivElement>(null)
  useEffect(() => {
    const t = window.setInterval(() => {
      const root = ref.current
      const box = root?.querySelector<HTMLInputElement>('[data-testid=grant-AssetsPost]')
      if (!root || !box) return
      window.clearInterval(t)
      box.click()
      window.setTimeout(() => root.querySelector<HTMLButtonElement>('button:not([disabled])')?.click(), 100)
    }, 50)
    return () => window.clearInterval(t)
  }, [])
  return <div ref={ref}>{card}</div>
}

const getRoute = {
  match: (p: string, m: string) => isGrants(p) && m === 'GET',
  reply: () => ({ status: 200, body: body({ [STOREKEEPER_ROLE]: ['AssetsRead', 'AssetsPost'] }) }),
}

export const roleGrantScreens: HarnessScreen[] = [
  {
    name: 'role-grant',
    routes: [
      {
        match: (p) => isGrants(p),
        reply: (state, _p, req) => {
          if (req && typeof req === 'object' && 'permissions' in req) {
            const sent = req as { role: string; permissions: string[] }
            return { status: 200, body: body({ [sent.role]: sent.permissions }) }
          }
          return {
            status: 200,
            body: body(state === 'empty' ? {} : { [STOREKEEPER_ROLE]: ['AssetsRead', 'AssetsPost'] }),
          }
        },
      },
    ],
    render: () => card,
  },
  {
    name: 'role-grant-loading',
    routes: [
      { match: (p) => isGrants(p), pending: true, reply: () => ({ status: 200, body: {} }) },
    ],
    render: () => card,
  },
  {
    name: 'role-grant-loaderror',
    routes: [
      { match: (p) => isGrants(p), reply: () => ({ status: 500, body: { title: 'Error', status: 500 } }) },
    ],
    render: () => card,
  },
  {
    name: 'role-grant-missing',
    routes: [
      { match: (p) => isGrants(p), reply: () => ({ status: 404, body: { title: 'Not Found', status: 404 } }) },
    ],
    render: () => card,
  },
  {
    name: 'role-grant-saving',
    routes: [getRoute, { match: (p, m) => isGrants(p) && m === 'PUT', pending: true, reply: () => ({ status: 200, body: {} }) }],
    render: () => <Driver />,
  },
  {
    name: 'role-grant-saveerror',
    routes: [getRoute, { match: (p, m) => isGrants(p) && m === 'PUT', reply: () => ({ status: 500, body: { title: 'Error', status: 500 } }) }],
    render: () => <Driver />,
  },
  {
    name: 'role-grant-saved',
    routes: [getRoute, { match: (p, m) => isGrants(p) && m === 'PUT', reply: (_s, _p, req) => ({ status: 200, body: body({ [(req as { role: string }).role]: (req as { permissions: string[] }).permissions }) }) }],
    render: () => <Driver />,
  },
]
