/** Harness fixtures of the Company signer panel (HR slice H1, row W3; BP-HR-04). The Chief HR Officer screen and
 *  its fixtures are gone (T-4555, owner D-276 point 1: the HR access is a role permission, not a list of people).
 *  Invented people only (D-261). Own file (one registry line). */
import { useEffect, type ReactElement } from 'react'
import { AuthContext, type AuthContextValue } from '@/auth/AuthContext'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import { hrRecordPanels } from '@/modules/hr/recordPanels'
import LegalEntitiesPage from '@/modules/org/LegalEntitiesPage'
import { RecordPanelsProvider } from '@/components/routing/RecordPanelsProvider'
import type { UserSession } from '@/types/api'
import { holdHarnessReady } from '../fixtureFetch'
import type { FixtureRoute, HarnessScreen } from '../types'

const AUTH = {
  session: { token: 'harness', tenant_id: 'harness-tenant' } as unknown as UserSession,
  isAuthenticated: true,
} as unknown as AuthContextValue

/** Sets the value of a controlled React input: the native setter, so React sees the change. */
function setInputValue(el: HTMLInputElement, value: string): void {
  const setter = Object.getOwnPropertyDescriptor(window.HTMLInputElement.prototype, 'value')?.set
  setter?.call(el, value)
  el.dispatchEvent(new Event('input', { bubbles: true }))
}

/* The Company signer PANEL of the legal-entity record (HR slice H1, row W3; BP-HR-04): the periods of one
   company, the empty state, the form and the refusal of an overlapping period. The Company signer is a setting
   of the company, so it is the tab `Signers` of the record of the legal company (owner rule of 15 Dec 2026):
   the fixture opens that record and its tab. Invented people only (D-261). */

const COMPANY = {
  record_id: 'le-1',
  entity_type: 'org_legal_entity',
  field_values: { code: 'DEMO-LE1', name: 'Invented Holding LLP', bin: '163956876601', active: true },
  deleted: false,
}

const PERIOD = {
  record_id: 's-1',
  legal_entity_id: 'le-1',
  name: 'Invented Director',
  title: 'Director',
  valid_from: '2026-01-01',
  valid_to: null,
}

/** The legal companies of the tenant: the record the panel hangs on. */
const companiesRoute: FixtureRoute = {
  match: (path, method) => method === 'POST' && path === '/api/v1/entities/query',
  reply: () => ({ status: 200, body: { items: [COMPANY], next_cursor: null } }),
}
/** The `hr` module is installed in this company: the tab of the legal-entity record shows. */
const hrInstalledRoute: FixtureRoute = {
  match: (path, method) => path === '/api/v1/me/modules' && method === 'GET',
  reply: () => ({
    status: 200,
    body: { installed_modules: [{ module_id: 'org', version: '1' }, { module_id: 'hr', version: '1' }] },
  }),
}
const signersRoute = (items: unknown[]): FixtureRoute => ({
  match: (path, method) => path === '/api/v1/modules/hr/signers' && method === 'GET',
  reply: () => ({ status: 200, body: { items } }),
})
/** The periods never answer: the panel waits for them (its loading state). */
const signersPendingRoute: FixtureRoute = {
  match: (path, method) => path === '/api/v1/modules/hr/signers' && method === 'GET',
  pending: true,
  reply: () => ({ status: 200, body: { items: [] } }),
}
/** The periods answer with a refusal: the load error (500) or the permission denied (403). */
const signersRefusedRoute = (status: number): FixtureRoute => ({
  match: (path, method) => path === '/api/v1/modules/hr/signers' && method === 'GET',
  reply: () => ({
    status,
    body: { type: 'about:blank', title: 'Error', status, detail: 'refused' },
  }),
})
const createSignerRoute = (status: number, body: unknown): FixtureRoute => ({
  match: (path, method) => path === '/api/v1/modules/hr/signers' && method === 'POST',
  reply: () => ({ status, body }),
})

const SIGNER_ACCESS = {
  status: 'ready' as const,
  info: { roles: [], platform_tenant: false, permissions: ['HrAccess', 'OrgStructureWrite'] },
}

/** The words of the tab in the three languages of the catalogue (the harness may shoot in any of them). */
const SIGNER_TAB_LABELS = ['Signers', 'Подписанты', 'Қол тайпалары']

/** The record of the legal company with its tab `Signers` open; `step` says how far the fixture drives it:
 *  `tab` opens the record and the tab, `form` writes the name, the title and the date, `save` presses the save,
 *  `edit` opens the row of the period, so the form carries its values (REQ-948: the change of a period). */
function SignerRecord({ step }: { step: 'tab' | 'form' | 'save' | 'edit' }): ReactElement {
  const end = step === 'tab' ? 2 : step === 'form' ? 4 : step === 'save' ? 5 : 4
  useEffect(() => {
    let done = 0
    let tries = 0
    const release = holdHarnessReady()
    const stop = (timer: number) => {
      window.clearInterval(timer)
      release()
    }
    const timer = window.setInterval(() => {
      if (step === 'edit') {
        // the edit mode of REQ-948: the row of the period opens the form with its values
        if (done === 0) {
          const row = document.querySelector<HTMLElement>('.lf-tree__row')
          if (row) {
            row.click()
            done = 1
          }
        } else if (done === 1) {
          const tab = Array.from(document.querySelectorAll<HTMLButtonElement>('[role="tab"]')).find((b) =>
            SIGNER_TAB_LABELS.includes(b.textContent?.trim() ?? ''),
          )
          if (tab) {
            tab.click()
            done = 2
          }
        } else if (done === 2) {
          const row = document.querySelector<HTMLElement>('[data-testid="hr-signer-row-s-1"]')
          if (row) {
            row.click()
            done = 3
          }
        } else if (done === 3) {
          const title = document.querySelector<HTMLInputElement>('[data-testid="hr-signer-title"]')
          if (title) {
            setInputValue(title, 'Chief Director')
            done = 4
          }
        }
      } else if (done === 0) {
        // the record of the company opens the panel of the screen
        const row = document.querySelector<HTMLElement>('.lf-tree__row')
        if (row) {
          row.click()
          done = 1
        }
      } else if (done === 1) {
        // the tab of the panel (the words are the catalogue's)
        const tab = Array.from(document.querySelectorAll<HTMLButtonElement>('[role="tab"]')).find((b) =>
          SIGNER_TAB_LABELS.includes(b.textContent?.trim() ?? ''),
        )
        if (tab) {
          tab.click()
          done = 2
        }
      } else if (done === 2 && end > 2) {
        const name = document.querySelector<HTMLInputElement>('[data-testid="hr-signer-name"]')
        if (name) {
          setInputValue(name, 'Invented Successor')
          const title = document.querySelector<HTMLInputElement>('[data-testid="hr-signer-title"]')
          if (title) setInputValue(title, 'CEO')
          done = 3
        }
      } else if (done === 3 && end > 3) {
        const date = document.querySelector<HTMLInputElement>('input[role="combobox"]')
        if (date) {
          setInputValue(date, '2026-03-01')
          done = 4
        }
      } else if (done === 4 && end > 4) {
        const save = document.querySelector<HTMLButtonElement>('[data-testid="hr-signer-save"]')
        if (save && !save.disabled) {
          save.click()
          done = 5
        }
      }
      if (done >= end && ++tries > 40) stop(timer)
    }, 50)
    return () => stop(timer)
  }, [end, step])
  // The tabs of the record come from the registry of the contributions; the fixture hands the HR
  // contribution over the provider, so the org module reads it without importing the HR module.
  return (
    <RecordPanelsProvider panels={hrRecordPanels}>
      <LegalEntitiesPage />
    </RecordPanelsProvider>
  )
}

/** The legal-company screen (the access of a named officer; the `hr` module is installed). */
function SignerPage({ step }: { step: 'tab' | 'form' | 'save' | 'edit' }): ReactElement {
  return (
    <AuthContext.Provider value={AUTH}>
      <AccessStateProvider state={SIGNER_ACCESS}>
        <div className="lf-main">
          <main className="lf-content">
            <SignerRecord step={step} />
          </main>
        </div>
      </AccessStateProvider>
    </AuthContext.Provider>
  )
}

const signerRoutes: FixtureRoute[] = [companiesRoute, hrInstalledRoute, signersRoute([PERIOD])]

export const hrSignerScreens: HarnessScreen[] = [
  { name: 'hr-signers', routes: signerRoutes, render: () => <SignerPage step="tab" /> },
  {
    name: 'hr-signers-empty',
    routes: [companiesRoute, hrInstalledRoute, signersRoute([])],
    render: () => <SignerPage step="tab" />,
  },
  {
    name: 'hr-signers-draft',
    routes: [...signerRoutes, createSignerRoute(201, PERIOD)],
    render: () => <SignerPage step="form" />,
  },
  {
    name: 'hr-signers-edit',
    routes: signerRoutes,
    render: () => <SignerPage step="edit" />,
  },
  {
    name: 'hr-signers-refused',
    routes: [
      ...signerRoutes,
      createSignerRoute(422, {
        type: 'about:blank',
        title: 'Unprocessable',
        status: 422,
        detail: 'signer_period_overlap',
      }),
    ],
    render: () => <SignerPage step="save" />,
  },
  // The states the panel renders that the picture of the row did not show: the periods load, the periods
  // fail to load and the periods are refused.
  {
    name: 'hr-signers-loading',
    routes: [companiesRoute, hrInstalledRoute, signersPendingRoute],
    render: () => <SignerPage step="tab" />,
  },
  {
    name: 'hr-signers-loaderror',
    routes: [companiesRoute, hrInstalledRoute, signersRefusedRoute(500)],
    render: () => <SignerPage step="tab" />,
  },
  {
    name: 'hr-signers-forbidden',
    routes: [companiesRoute, hrInstalledRoute, signersRefusedRoute(403)],
    render: () => <SignerPage step="tab" />,
  },
]

export const hrScreens: HarnessScreen[] = [...hrSignerScreens]
