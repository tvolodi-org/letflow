/** Harness fixtures of the required fields of a form (REQ-961).
 *
 *  The gui review of 27 Dec 2026 asked for the picture of the states a user meets when a form refuses
 *  the record: the summary of a long form at the top of the form, the error of a wrong field under its
 *  field, and the answer of the server that refuses one field of the write. Those states come from a
 *  press on Save, so the screen drives itself and holds the ready signal until the press is done.
 */
import { useEffect, type ReactElement } from 'react'
import { AuthContext, type AuthContextValue } from '@/auth/AuthContext'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import type { AccessState } from '@/auth/access/types'
import LocationTreePage from '@/modules/locations/LocationTreePage'
import LegalEntitiesPage from '@/modules/org/LegalEntitiesPage'
import type { UserSession } from '@/types/api'
import { holdHarnessReady } from '../fixtureFetch'
import type { FixtureRoute, HarnessScreen } from '../types'
import { locationsDataRoutes } from './locations'
import { orgQueryRoutes } from '../orgFixtures'

const AUTH = {
  session: { token: 'harness', tenant_id: 'harness-tenant' } as unknown as UserSession,
  isAuthenticated: true,
  isLoading: false,
  loginSource: null,
} as unknown as AuthContextValue

const ACCESS: AccessState = {
  status: 'ready',
  info: { roles: [], platform_tenant: false, permissions: ['OrgStructureWrite', 'LocationsWrite'] },
}

/** One step of a driver: a click on an element, or a text typed into a field. */
type Step = { click?: string; type?: [string, string] }

/** Drives the screen after the mount: the steps one after another, each when its element is on screen.
 *  The ready signal is held until the last step is done, so the capture shows the state the user meets
 *  and not the state before the press. */
function Driver({ steps }: { steps: readonly Step[] }) {
  useEffect(() => {
    const release = holdHarnessReady()
    let at = 0
    let tries = 0
    const timer = window.setInterval(() => {
      tries += 1
      const step = steps[at]
      if (!step) {
        window.clearInterval(timer)
        window.setTimeout(release, 400)
        return
      }
      if (step.click) {
        const button = document.querySelector<HTMLElement>(`[data-testid="${step.click}"]`)
        if (button) {
          button.click()
          at += 1
          return
        }
      }
      if (step.type) {
        const [name, value] = step.type
        const input = document.querySelector<HTMLInputElement>(`input[name="${name}"]`)
        if (input) {
          const setter = Object.getOwnPropertyDescriptor(window.HTMLInputElement.prototype, 'value')?.set
          setter?.call(input, value)
          input.dispatchEvent(new Event('input', { bubbles: true }))
          at += 1
          return
        }
      }
      if (tries > 300) {
        window.clearInterval(timer)
        window.setTimeout(release, 200)
      }
    }, 20)
    return () => {
      window.clearInterval(timer)
      release()
    }
  }, [steps])
  return null
}

/** The create form of a location, then the press on Save: the summary of the long form stands at the top
 *  of the form and every wrong field carries the error that names it (REQ-961). */
const LOCATION_STEPS: readonly Step[] = [{ click: 'loc-create' }, { click: 'loc-save' }]

/** The create form of a legal company, filled in, then the press on Save: the server refuses the name, so
 *  the error of that field names it and the reason of the server. */
const LEGAL_STEPS: readonly Step[] = [
  { click: 'org-create' },
  { type: ['code', 'LE9'] },
  { type: ['name', 'Demo Holding LLP'] },
  { type: ['bin', '111111111111'] },
  { click: 'org-save' },
]

/** The answer of the server that refuses the name of the legal company (the RFC 9457 body with the
 *  extension "field": the client reads it in web/src/modules/org/orgModel.ts::reasonOf). */
const refuseNameRoute: FixtureRoute = {
  match: (path, method) => method === 'POST' && path === '/api/v1/modules/org/legal-entities',
  reply: () => ({
    status: 422,
    body: { type: 'about:blank', title: 'A value is not valid.', reason: 'field_invalid', field: 'name', status: 422 },
  }),
}

export const formRequiredScreens: HarnessScreen[] = [
  {
    name: 'locations-create-invalid',
    routes: locationsDataRoutes,
    render: () => (
      <AuthContext.Provider value={AUTH}>
        <AccessStateProvider state={ACCESS}>
          <div className="lf-main">
            <main className="lf-content">
              <LocationTreePage />
              <Driver steps={LOCATION_STEPS} />
            </main>
          </div>
        </AccessStateProvider>
      </AuthContext.Provider>
    ),
  },
  {
    name: 'org-legal-create-invalid',
    routes: [...orgQueryRoutes, refuseNameRoute],
    render: () => (
      <AuthContext.Provider value={AUTH}>
        <AccessStateProvider state={ACCESS}>
          <main className="lf-content">
            <LegalEntitiesPage />
            <Driver steps={LEGAL_STEPS} />
          </main>
        </AccessStateProvider>
      </AuthContext.Provider>
    ),
  },
]
