/** Harness screens of the "Roles and permissions" card (T-4555, owner D-276 point 1). `default` = the stored grants of
 *  the first role, `empty` = no grant, `error` = load error with retry; `role-grant-missing` = the route answers 404,
 *  `role-grant-loading` = the read never answers (the card shows its loading state), `role-grant-loaderror` = the read
 *  fails (the card shows its load-error banner with the retry), `role-grant-saving` / `role-grant-saveerror` /
 *  `role-grant-saved` = the states of the save; `role-grant-hr` = the card with the HR role picked (the boxes of the
 *  HR permissions are the ones the owner granted), `role-grant-hr-unticked` = the same card before the grant. */
import { useEffect, useRef } from 'react'
import { AuthContext, type AuthContextValue } from '@/auth/AuthContext'
import { STOREKEEPER_ROLE, TASK_WORKER_ROLE, TENANT_ADMIN_ROLE } from '@/auth/access'
import RolePermissionsCard from '@/pages/admin/RolePermissionsCard'
import { holdHarnessReady } from './fixtureFetch'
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

/** The rows of the HR screens: the tenant administrator's row is the row the server sends for that role
 *  (`Authorization.grantable/0` gives every tenant-assignable role the two HR permissions). The example of
 *  the screen is the tenant administrator -- a role with FEW holders (T-4555, the owner's question of
 *  15 Dec 2026: the grant reaches EVERY holder of the role, so the example is a role with few of them). */
const hrBody = (roles: Record<string, string[]>) => ({
  roles,
  grantable: {
    [STOREKEEPER_ROLE]: ['AssetsRead', 'AssetsPost'],
    [TENANT_ADMIN_ROLE]: ['HrAccess', 'HrOrdersSignRead'],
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

/** Picks the tenant administrator role in the role picker, the way the user picks it: the native setter of the
 *  select and the change event the browser sends. The screen holds the ready signal until the card has drawn the
 *  boxes of the picked role, so the shot shows the picked role and not the card before the pick. */
function PickHrRole() {
  useEffect(() => {
    const hold = holdHarnessReady()
    const timer = window.setInterval(() => {
      const select = document.querySelector<HTMLSelectElement>(
        '[data-testid=role-grant-card] select[name=role-grant-role]',
      )
      if (!select) return
      window.clearInterval(timer)
      Object.getOwnPropertyDescriptor(HTMLSelectElement.prototype, 'value')?.set?.call(select, TENANT_ADMIN_ROLE)
      select.dispatchEvent(new Event('change', { bubbles: true }))
      // The card draws the boxes of the picked role in the next render; the ready signal waits for the quiet
      // of the fixture requests, so the shot comes after that render.
      window.setTimeout(hold, 200)
    }, 25)
    return () => {
      window.clearInterval(timer)
      hold()
    }
  }, [])
  return card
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
  {
    // The card with the tenant administrator role picked and the HR permission ticked: the state the tenant
    // administrator leaves the card in after granting the HR access to a role (the owner defect, D-276).
    name: 'role-grant-hr',
    routes: [
      { match: (p, m) => isGrants(p) && m === 'GET', reply: () => ({ status: 200, body: hrBody({ [TENANT_ADMIN_ROLE]: ['HrAccess'] }) }) },
    ],
    render: () => <PickHrRole />,
  },
  {
    // The same card before the grant: the boxes of the HR permissions are empty.
    name: 'role-grant-hr-unticked',
    routes: [
      { match: (p, m) => isGrants(p) && m === 'GET', reply: () => ({ status: 200, body: hrBody({ [TENANT_ADMIN_ROLE]: [] }) }) },
    ],
    render: () => <PickHrRole />,
  },
]
