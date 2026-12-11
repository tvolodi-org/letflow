/** Harness fixtures of the Chief HR Officer screen (HR slice H1, row W1; BP-HR-02): the list of the officers,
 *  the empty list, the load error, the loading state, the editing state (a user picked and a reason written)
 *  and the refusal of the save. Invented users only (D-261). Own file (one registry line). */
import { useEffect, type ReactElement } from 'react'
import { AuthContext, type AuthContextValue } from '@/auth/AuthContext'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import { RequirePermission } from '@/auth/access'
import HrOfficersPage from '@/modules/hr/HrOfficersPage'
import type { UserSession } from '@/types/api'
import { holdHarnessReady } from '../fixtureFetch'
import type { FixtureRoute, HarnessScreen } from '../types'

/** Two invented officers of the company and a third user that may be named. */
const OFFICERS = ['u-1', 'u-2']
const USER = (id: string, name: string, email: string) => ({
  id,
  username: id,
  display_name: name,
  email,
  status: 'active',
  auth_source: 'local',
  inserted_at: '2026-12-01T09:00:00Z',
  updated_at: '2026-12-01T09:00:00Z',
})
const USERS = [
  USER('u-1', 'Invented Person One', 'one@example.test'),
  USER('u-2', 'Invented Person Two', 'two@example.test'),
  USER('u-3', 'Invented Person Three', 'three@example.test'),
]

const officersRoute = (list: string[]): FixtureRoute => ({
  match: (path, method) => path === '/api/v1/modules/hr/officers' && method === 'GET',
  reply: () => ({ status: 200, body: { officers: list } }),
})
const usersRoute: FixtureRoute = {
  match: (path, method) => path === '/api/v1/identity/users' && method === 'GET',
  reply: () => ({ status: 200, body: { items: USERS, next_cursor: null, count: USERS.length } }),
}
const putRoute = (status: number, body: unknown): FixtureRoute => ({
  match: (path, method) => path === '/api/v1/modules/hr/officers' && method === 'PUT',
  reply: () => ({ status, body }),
})

const AUTH = {
  session: { token: 'harness', tenant_id: 'harness-tenant' } as unknown as UserSession,
  isAuthenticated: true,
} as unknown as AuthContextValue
const ACCESS = {
  status: 'ready' as const,
  info: { roles: [], platform_tenant: false, permissions: ['HrOfficersManage'] },
}

const page = (): ReactElement => (
  <AuthContext.Provider value={AUTH}>
    <AccessStateProvider state={ACCESS}>
      <div className="lf-main">
        <main className="lf-content">
          <RequirePermission permission="HrOfficersManage">
            <HrOfficersPage />
          </RequirePermission>
        </main>
      </div>
    </AccessStateProvider>
  </AuthContext.Provider>
)

/** Sets the value of a controlled React input: the native setter, so React sees the change. */
function setInputValue(el: HTMLInputElement, value: string): void {
  const setter = Object.getOwnPropertyDescriptor(window.HTMLInputElement.prototype, 'value')?.set
  setter?.call(el, value)
  el.dispatchEvent(new Event('input', { bubbles: true }))
}

/** Picks a user, adds it and writes the reason — the editing state of the screen. */
function Drive({ save }: { save: boolean }): ReactElement {
  useEffect(() => {
    let step = 0
    let tries = 0
    const release = holdHarnessReady()
    const stop = (timer: number) => {
      window.clearInterval(timer)
      release()
    }
    const timer = window.setInterval(() => {
      if (step === 0) {
        const select = document.querySelector<HTMLSelectElement>('[name="hr-officer-user"]')
        if (select) {
          select.value = 'u-3'
          select.dispatchEvent(new Event('change', { bubbles: true }))
          step = 1
        }
      } else if (step === 1) {
        const add = document.querySelector<HTMLButtonElement>('[data-testid="hr-officers-add"]')
        if (add && !add.disabled) {
          add.click()
          step = 2
        }
      } else if (step === 2) {
        const reason = document.querySelector<HTMLInputElement>('#hr-officer-reason')
        if (reason) {
          setInputValue(reason, 'Quarterly staffing plan')
          step = save ? 3 : 4
        }
      } else if (step === 3) {
        const saveButton = document.querySelector<HTMLButtonElement>('[data-testid="hr-officers-save"]')
        if (saveButton && !saveButton.disabled) {
          saveButton.click()
          step = 4
        }
      } else if (step === 4) {
        const done = document.querySelector('[data-testid="hr-officers-remove-u-3"]')
        if (done || ++tries > 300) stop(timer)
      }
    }, 50)
    return () => stop(timer)
  }, [save])
  return <HrOfficersPage />
}

const drivenPage = (save: boolean): ReactElement => (
  <AuthContext.Provider value={AUTH}>
    <AccessStateProvider state={ACCESS}>
      <div className="lf-main">
        <main className="lf-content">
          <RequirePermission permission="HrOfficersManage">
            <Drive save={save} />
          </RequirePermission>
        </main>
      </div>
    </AccessStateProvider>
  </AuthContext.Provider>
)

const listRoutes: FixtureRoute[] = [officersRoute(OFFICERS), usersRoute]
const emptyRoutes: FixtureRoute[] = [officersRoute([]), usersRoute]
const refusedBody = {
  type: 'about:blank',
  title: 'Not Found',
  status: 404,
  detail: 'user_not_found',
}

export const hrScreens: HarnessScreen[] = [
  { name: 'hr-officers', routes: listRoutes, render: () => page() },
  { name: 'hr-officers-empty', routes: emptyRoutes, render: () => page() },
  { name: 'hr-officers-error', routes: listRoutes, render: () => page() },
  { name: 'hr-officers-loading', routes: listRoutes, render: () => page() },
  {
    name: 'hr-officers-draft',
    routes: [...listRoutes, putRoute(200, { officers: [...OFFICERS, 'u-3'] })],
    render: () => drivenPage(false),
  },
  {
    name: 'hr-officers-refused',
    routes: [...listRoutes, putRoute(404, refusedBody)],
    render: () => drivenPage(true),
  },
]
