/** Harness screens of T-5432: the Users list and the user detail on the shared header, fields and dialog.
 *  `t5432-users`, `-nomatch` (searched, nothing found), `-error` (load error), `-create` (form, refused save),
 *  `t5432-user` (detail), `-saved`, `-deactivate` (the question). Invented data only. */
import { useEffect } from 'react'
import { AuthContext } from '@/auth/AuthContext'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import { ROLES } from '@/auth/access'
import type { AccessState } from '@/auth/access/types'
import UserDetailPage from '@/pages/admin/UserDetailPage'
import UsersPage from '@/pages/admin/UsersPage'
import { AUTH } from '../importFixtures'
import { holdHarnessReady } from '../fixtureFetch'
import type { FixtureRoute, HarnessScreen } from '../types'

const ACCESS: AccessState = {
  status: 'ready',
  info: { roles: [], platform_tenant: false, permissions: ['UsersGroupsRolesManage'] },
}

const ROLE_ITEMS = [ROLES[0], ROLES[ROLES.length - 1]].map((name, i) => ({ id: `r${i}`, name, kind: 'platform_role' }))
// A custom role bound to the group of the user: the user page names it under the role list.
const CUSTOM = { id: 'r9', name: 'HR clerk', kind: 'platform_role', group_id: 'g1' }

const USERS = [
  { id: 'u1', username: 'aigerim.sarsenova', display_name: 'Aigerim Sarsenova', email: 'aigerim@example.test', status: 'active', roles: [ROLES[0]] },
  { id: 'u2', username: 'dauren', display_name: 'Dauren Omarov', email: 'dauren@example.test', status: 'inactive', roles: [] },
].map((u) => ({ ...u, auth_source: 'internal', inserted_at: '2026-11-06T09:00:00Z', updated_at: '2026-11-06T09:00:00Z', role_ids: ['r0'], group_ids: ['g1'] }))

function routes(load: 'ok' | 'error' | 'empty' = 'ok'): FixtureRoute[] {
  return [
    { match: (p, m) => m === 'PATCH' && p.endsWith('/identity/users/u1'), reply: () => ({ status: 200, body: USERS[0] }) },
    { match: (p, m) => m === 'POST' && p.endsWith('/identity/users'), reply: () => ({ status: 422, body: { title: 'Unprocessable Entity' } }) },
    { match: (p, m) => m === 'GET' && p.endsWith('/identity/users/u1'), reply: () => ({ status: 200, body: USERS[0] }) },
    { match: (p, m) => m === 'GET' && p === '/api/v1/identity/users',
      reply: () => load === 'error'
        ? { status: 500, body: { title: 'Server error' } }
        : { status: 200, body: { items: load === 'empty' ? [] : USERS } } },
    { match: (p, m) => m === 'GET' && p.endsWith('/identity/roles'), reply: () => ({ status: 200, body: { items: [...ROLE_ITEMS, CUSTOM] } }) },
    { match: (p, m) => m === 'GET' && p === '/api/v1/tenant/custom-roles', reply: () => ({ status: 200, body: { roles: [{ name: CUSTOM.name }] } }) },
    { match: (p, m) => m === 'GET' && p.endsWith('/identity/groups'),
      reply: () => ({ status: 200, body: { items: [{ id: 'g1', name: 'warehouse', display_name: 'Warehouse team' }, { id: 'g2', name: 'hr', display_name: 'HR clerks' }] } }) },
  ]
}

const testIdButton = (id: string) => () => document.querySelector<HTMLElement>(`[data-testid="${id}"] button`)

/** Runs the steps in order, each once its target exists, and holds the harness until `until` shows. */
function Driver({ steps, until, children }: { steps: Array<() => boolean>; until: string; children: React.ReactElement }) {
  useEffect(() => {
    const release = holdHarnessReady()
    let next = 0
    let tries = 0
    const timer = window.setInterval(() => {
      if (next < steps.length && steps[next]()) next += 1
      if ((next === steps.length && document.querySelector(until)) || ++tries > 200) {
        window.clearInterval(timer)
        release()
      }
    }, 30)
    return () => {
      window.clearInterval(timer)
      release()
    }
  }, [steps, until])
  return children
}

const click = (find: () => HTMLElement | null) => () => {
  const el = find()
  el?.click()
  return el != null
}

const typeSearch = () => {
  const input = document.querySelector<HTMLInputElement>('[data-testid="admin-users-search"]')
  if (!input) return false
  Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value')?.set?.call(input, 'zzz')
  input.dispatchEvent(new Event('input', { bubbles: true }))
  return true
}
const pressEnter = () => {
  const input = document.querySelector<HTMLInputElement>('[data-testid="admin-users-search"]')
  if (!input || input.value !== 'zzz') return false
  input.dispatchEvent(new KeyboardEvent('keydown', { key: 'Enter', bubbles: true }))
  return true
}

const NOMATCH = [typeSearch, pressEnter]
const CREATE = [
  click(testIdButton('admin-users-new')),
  click(() => Array.from(document.querySelectorAll<HTMLElement>('.lf-card__body .lf-btn--primary'))[0] ?? null),
]
const SAVE = [click(testIdButton('admin-user-save'))]
const DEACTIVATE = [click(testIdButton('admin-user-deactivate'))]

function screen(name: string, page: React.ReactElement, extra: Partial<HarnessScreen> = {}): HarnessScreen {
  return {
    name,
    routes: routes(),
    render: () => (
      <AuthContext.Provider value={AUTH}>
        <AccessStateProvider state={ACCESS}>
          <main className="lf-content">{page}</main>
        </AccessStateProvider>
      </AuthContext.Provider>
    ),
    ...extra,
  }
}

const detail = { initialPath: '/u1', routePattern: '/:userId' }

export const usersT5432Screens: HarnessScreen[] = [
  screen('t5432-users', <UsersPage />),
  screen('t5432-users-nomatch', <Driver steps={NOMATCH} until='[data-testid="datatable-empty-state"]'><UsersPage /></Driver>, { routes: routes('empty') }),
  screen('t5432-users-error', <UsersPage />, { routes: routes('error') }),
  screen('t5432-users-create', <Driver steps={CREATE} until='[data-testid="admin-users-save-error"]'><UsersPage /></Driver>),
  screen('t5432-user', <UserDetailPage />, detail),
  screen('t5432-user-saved', <Driver steps={SAVE} until='[data-testid="admin-user-submit-message"]'><UserDetailPage /></Driver>, detail),
  screen('t5432-user-deactivate', <Driver steps={DEACTIVATE} until='[data-testid="deactivate-user-dialog"]'><UserDetailPage /></Driver>, detail),
]
