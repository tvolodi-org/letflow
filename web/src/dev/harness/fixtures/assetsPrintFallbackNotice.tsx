/** Harness fixtures of the notice of the shared print helper (REQ-943 criterion 5): the print answer says that the
 *  STANDARD layout was printed instead of the company's own copy (`x-letflow-template-layout: standard-fallback`),
 *  and the shared toast store shows ONE warning. The screen is the real asset card screen and the print goes
 *  through the real helper (the shared `usePdfDownload`), so the shot shows the notice as a user sees it.
 *  Invented data only. Own file (one registry line). */
import { useEffect, type ReactElement } from 'react'
import { AuthContext, type AuthContextValue } from '@/auth/AuthContext'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import { ToastContainer } from '@/components/ui/Toast'
import AssetCardsPage from '@/modules/assets/AssetCardsPage'
import type { EntityRecord, UserSession } from '@/types/api'
import { holdHarnessReady } from '../fixtureFetch'
import type { FixtureRoute, HarnessScreen } from '../types'

const rec = (id: string, type: string, fields: Record<string, unknown>): EntityRecord => ({
  record_id: id,
  entity_type: type,
  field_values: { active: true, ...fields },
  deleted: false,
  entity_def_version: '1',
  last_event_global_seq: 1,
})

const MASTERS: Record<string, EntityRecord[]> = {
  assets_card: [rec('c-1', 'assets_card', { inventory_number: 'FA-0001', name: 'Delivery van Gazelle Next', kind: 'fixed', org_unit_id: 'u-wh' })],
  org_unit: [rec('u-wh', 'org_unit', { code: 'WH', name: 'Warehouse team' })],
  location_node: [rec('l-1', 'location_node', { code: 'WH-A1', name: 'Warehouse A, rack 1' })],
  org_employee: [
    rec('e-1', 'org_employee', { code: 'E-014', full_name: 'Aigul Nurlanovna', name: 'Aigul Nurlanovna' }),
    rec('e-2', 'org_employee', { code: 'E-027', full_name: 'Bolat Serikov', name: 'Bolat Serikov' }),
  ],
}

const ROW = { asset: 'c-1', org_unit: 'u-wh', location: 'l-1', material_responsible: 'e-1', actual_user: 'e-2', unit_ref: 'pcs', quantity: '1.000000000' }

type Clause = { field: string; op: string; value?: unknown }

const CARD_ROUTES: FixtureRoute[] = [
  {
    match: (path, method) => path === '/api/v1/entities/query' && method === 'POST',
    reply: (_s, _p, body) => {
      const b = (body ?? {}) as { entity_type?: string; filters?: Clause[] }
      const filters = b.filters ?? []
      const onlyActive = filters.some((f) => f.field === 'active' && f.value === true)
      const ids = filters.find((f) => f.field === 'record_id' && f.op === 'in')?.value
      const one = filters.find((f) => f.field === 'record_id' && f.op === 'eq')?.value
      const items = (MASTERS[b.entity_type ?? ''] ?? []).filter(
        (r) =>
          (!onlyActive || r.field_values['active'] === true) &&
          (!Array.isArray(ids) || ids.includes(r.record_id)) &&
          (one === undefined || r.record_id === one),
      )
      return { status: 200, body: { items, next_cursor: null } }
    },
  },
  {
    match: (path, method) => /\/modules\/assets\/cards\/[^/]+\/lock$/.test(path) && method === 'GET',
    reply: () => ({ status: 200, body: { posted: false, held: false } }),
  },
  {
    match: (path, method) => path === '/api/v1/modules/assets/balances' && method === 'GET',
    reply: () => ({ status: 200, body: { ledger_seq: 5, coverage: 'visible_only', next_cursor: null, rows: [ROW] } }),
  },
  { match: (path, method) => path.startsWith('/api/v1/modules/assets/') && method !== 'GET', reply: () => ({ status: 200, body: {} }) },
]

/** The print answer of a form whose own copy is out of date: the standard layout was printed instead of it
 *  (the two headers of REQ-943 criterion 2). The file itself is the PDF of the standard layout. */
const PRINTED = new Blob([new Uint8Array([0x25, 0x50, 0x44, 0x46, 0x2d, 0x31, 0x2e, 0x37])], { type: 'application/pdf' })

const printFallsBack: FixtureRoute = {
  match: (path, method) => /\/modules\/assets\/cards\/[^/]+\/print$/.test(path) && method === 'GET',
  reply: () => ({
    status: 200,
    body: PRINTED,
    headers: {
      'x-letflow-template-layout': 'standard-fallback',
      'x-letflow-own-template': 'outdated',
      'Content-Disposition': 'attachment; filename="FA-0001_DA-2.pdf"',
    },
  }),
}

const AUTH = { session: { token: 'harness', tenant_id: 'harness-tenant' } as unknown as UserSession, isAuthenticated: true } as unknown as AuthContextValue
const ACCESS = {
  status: 'ready' as const,
  info: { roles: [], platform_tenant: false, permissions: ['AssetsRead', 'AssetsPost', 'AssetsReverse', 'AssetsCardWrite'] },
}

/** Harness only: prints the card form once the menu is open (a shot cannot click), and holds the ready signal
 *  until the notice of the shared toast store is on the screen: the notice closes itself after four seconds, so
 *  the shot must be taken right after it appears. */
function PrintTheForm({ children }: { children: ReactElement }): ReactElement {
  useEffect(() => {
    const release = holdHarnessReady()
    const ids = ['official-form-menu', 'form-da2-pdf']
    let next = 0
    const timer = window.setInterval(() => {
      if (next < ids.length) {
        const el = document.querySelector<HTMLElement>(`[data-testid="${ids[next]}"]`)
        if (el) {
          el.click()
          next += 1
        }
        return
      }
      if (document.querySelector('[data-testid="toast-container"]')) {
        window.clearInterval(timer)
        release()
      }
    }, 50)
    // The failsafe: the harness settles even when the print never answers, so the shot is taken of the screen.
    const failsafe = window.setTimeout(() => {
      window.clearInterval(timer)
      release()
    }, 2500)
    return () => {
      window.clearInterval(timer)
      window.clearTimeout(failsafe)
      release()
    }
  }, [])
  return children
}

const withAuth = (page: ReactElement): ReactElement => (
  <AuthContext.Provider value={AUTH}>
    <AccessStateProvider state={ACCESS}>
      <div className="lf-main">
        <main className="lf-content">{page}</main>
      </div>
      <ToastContainer />
    </AccessStateProvider>
  </AuthContext.Provider>
)

/** Harness only: opens the print menu of the card (a shot cannot click): the state BEFORE the print. */
function OpenPrintMenu({ children }: { children: ReactElement }): ReactElement {
  useEffect(() => {
    const t = window.setInterval(() => {
      const el = document.querySelector<HTMLElement>('[data-testid="official-form-menu"]')
      if (el) {
        el.click()
        window.clearInterval(t)
      }
    }, 50)
    return () => window.clearInterval(t)
  }, [])
  return children
}

export const assetsPrintFallbackNoticeScreens: HarnessScreen[] = [
  {
    name: 'asset-card-print-fallback-notice',
    routes: [printFallsBack, ...CARD_ROUTES],
    render: () => withAuth(<PrintTheForm><AssetCardsPage initialSelectedId="c-1" /></PrintTheForm>),
  },
  {
    name: 'asset-card-print-form-menu',
    routes: CARD_ROUTES,
    render: () => withAuth(<OpenPrintMenu><AssetCardsPage initialSelectedId="c-1" /></OpenPrintMenu>),
  },
]
