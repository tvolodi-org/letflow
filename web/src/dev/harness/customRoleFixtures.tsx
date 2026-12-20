/** Harness screens of the custom roles (T-4821, tenant-defined roles 3/3, owner decision 15 Dec 2026).
 *  `custom-roles` = the card with two roles (state `empty` = none); `custom-roles-form` = the create form with the HR
 *  box ticked; `custom-roles-edit` = the edit form of the role that holds a permission; `custom-roles-delete` = the
 *  confirmation of a role with bound groups; `custom-roles-refused` = the create refused (name in use);
 *  `custom-roles-loading` / `custom-roles-loaderror` = the read never answers / fails; `group-role-binding` = the role
 *  picker of the members dialog of a group; `user-custom-roles` = the read-only line of the user page. */
import { useEffect, useRef, type ReactNode } from 'react'
import { AuthContext, type AuthContextValue } from '@/auth/AuthContext'
import { STOREKEEPER_ROLE } from '@/auth/access'
import CustomRolesCard from '@/pages/admin/CustomRolesCard'
import GroupRoleBinding from '@/pages/admin/GroupRoleBinding'
import UserCustomRolesLine from '@/pages/admin/UserCustomRolesLine'
import type { Role } from '@/types/api'
import { holdHarnessReady } from './fixtureFetch'
import type { HarnessScreen } from './types'

const AUTH = {
  session: { tenant_id: 'harness-tenant' },
  isAuthenticated: true,
} as unknown as AuthContextValue

const wrap = (node: ReactNode) => (
  <AuthContext.Provider value={AUTH}>
    <div style={{ padding: 'var(--space-6)', maxWidth: '60rem' }}>{node}</div>
  </AuthContext.Provider>
)

const isList = (p: string) => p === '/api/v1/tenant/custom-roles'
const isGrantable = (p: string) => p === '/api/v1/tenant/custom-roles/grantable'
const isGrants = (p: string) => p === '/api/v1/tenant/role-grants'

const ROLES = [
  { name: 'HR clerk', permissions: ['HrAccess'], bound_groups: 2 },
  { name: 'Asset viewer', permissions: ['AssetsRead'], bound_groups: 0 },
]
const GRANTABLE = [
  { id: 'HrAccess', module: 'hr' },
  { id: 'HrOrdersSignRead', module: 'hr' },
  { id: 'AssetsRead', module: 'assets' },
  { id: 'AssetsPost', module: 'assets' },
]

const dataRoutes = (roles: unknown[]) => [
  { match: (p: string, m: string) => isList(p) && m === 'GET', reply: () => ({ status: 200, body: { roles } }) },
  { match: (p: string, m: string) => isGrantable(p) && m === 'GET', reply: () => ({ status: 200, body: { grantable: GRANTABLE } }) },
]

/** Clicks the named test ids in order (`id=text` types the text into the input), 120 ms apart, once each has drawn; the ready signal waits for the last one. */
function ClickDriver(props: { ids: string[]; children: ReactNode }) {
  const ref = useRef<HTMLDivElement>(null)
  useEffect(() => {
    const hold = holdHarnessReady()
    let at = 0
    const timer = window.setInterval(() => {
      const root = ref.current
      const [id, text] = props.ids[at].split('=')
      const el = root?.querySelector<HTMLElement>(`[data-testid="${id}"]`)
      if (!root || !el) return
      if (text !== undefined) {
        // typing: the native setter of the input and the event the browser sends
        Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value')?.set?.call(el, text)
        el.dispatchEvent(new Event('input', { bubbles: true }))
      } else el.click()
      at += 1
      if (at >= props.ids.length) {
        window.clearInterval(timer)
        window.setTimeout(hold, 250)
      }
    }, 120)
    return () => {
      window.clearInterval(timer)
      hold()
    }
  }, [props.ids])
  return <div ref={ref}>{props.children}</div>
}

const card = wrap(<CustomRolesCard />)

const role = (name: string, group_id: string): Role =>
  ({ id: `id-${name}`, name, is_system: false, permissions: [], kind: 'platform_role', group_id })

export const customRoleScreens: HarnessScreen[] = [
  {
    name: 'custom-roles',
    routes: [
      { match: (p, m) => isList(p) && m === 'GET', reply: (state) => ({ status: 200, body: { roles: state === 'empty' ? [] : ROLES } }) },
      { match: (p, m) => isGrantable(p) && m === 'GET', reply: () => ({ status: 200, body: { grantable: GRANTABLE } }) },
    ],
    render: () => card,
  },
  {
    name: 'custom-roles-form',
    routes: dataRoutes(ROLES),
    render: () => wrap(<ClickDriver ids={['custom-role-new', 'custom-grant-HrAccess']}><CustomRolesCard /></ClickDriver>),
  },
  {
    name: 'custom-roles-edit',
    routes: dataRoutes(ROLES),
    render: () => wrap(<ClickDriver ids={['custom-role-edit-Asset viewer', 'custom-grant-AssetsPost']}><CustomRolesCard /></ClickDriver>),
  },
  {
    name: 'custom-roles-delete',
    routes: dataRoutes(ROLES),
    render: () => wrap(<ClickDriver ids={['custom-role-delete-HR clerk']}><CustomRolesCard /></ClickDriver>),
  },
  {
    name: 'custom-roles-refused',
    routes: [
      ...dataRoutes(ROLES),
      { match: (p, m) => isList(p) && m === 'POST', reply: () => ({ status: 409, body: { title: 'Conflict', status: 409, detail: 'name_in_use' } }) },
    ],
    render: () => wrap(<ClickDriver ids={['custom-role-new', 'custom-grant-HrAccess', 'custom-role-name=Asset viewer', 'custom-role-save']}><CustomRolesCard /></ClickDriver>),
  },
  {
    name: 'custom-roles-loading',
    routes: [{ match: (p) => isList(p), pending: true, reply: () => ({ status: 200, body: {} }) }],
    render: () => card,
  },
  {
    name: 'custom-roles-loaderror',
    routes: [{ match: (p) => isList(p), reply: () => ({ status: 500, body: { title: 'Error', status: 500 } }) }],
    render: () => card,
  },
  {
    name: 'group-role-binding',
    routes: [
      ...dataRoutes(ROLES),
      { match: (p, m) => isGrants(p) && m === 'GET', reply: () => ({ status: 200, body: { roles: {}, grantable: { [STOREKEEPER_ROLE]: ['AssetsRead'] } } }) },
    ],
    render: () => wrap(<GroupRoleBinding groupId="g1" roles={[role('HR clerk', 'g2')]} />),
  },
  {
    name: 'user-custom-roles',
    routes: dataRoutes(ROLES),
    render: () =>
      wrap(
        <UserCustomRolesLine
          groupIds={['g1']}
          roles={[role('HR clerk', 'g1')]}
          groups={[{ id: 'g1', label: 'HR clerks' }]}
        />,
      ),
  },
]
