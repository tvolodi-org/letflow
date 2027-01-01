/** Harness fixtures of the asset OPENING document screens (T-1877). Invented data only. Own file (one registry line).
 *  Cards carry their kind, cost, accumulated depreciation and acquisition date (read-only in the lines); the check route
 *  answers a result with reasons on two lines. */
import { useEffect, type ReactElement } from 'react'
import { AuthContext, type AuthContextValue } from '@/auth/AuthContext'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import DocumentNewPage from '@/modules/assets/documents/DocumentNewPage'
import DocumentPage from '@/modules/assets/documents/DocumentPage'
import type { EntityRecord, UserSession } from '@/types/api'
import type { FixtureRoute, HarnessScreen } from '../types'
import { holdHarnessReady } from '../fixtureFetch'
import { ClickButton, EDIT_LABELS, SAVE_LABELS, routes as baseRoutes } from './assetsDocuments'

const rec = (id: string, type: string, fields: Record<string, unknown>): EntityRecord => ({
  record_id: id, entity_type: type, field_values: { active: true, ...fields }, deleted: false, entity_def_version: '1', last_event_global_seq: 1,
})
const CARDS: EntityRecord[] = [
  rec('a1', 'assets_card', { inventory_number: 'FA-0101', name: 'Delivery van Gazelle Next', kind: 'fixed', acquisition_cost: '8450000.00', accumulated_depreciation: '2112500.00', acquisition_date: '2022-03-15' }),
  rec('a2', 'assets_card', { inventory_number: 'LV-0201', name: 'Monitor 27 inch', kind: 'low_value', acquisition_cost: '85000.00', accumulated_depreciation: '0.00', acquisition_date: '2024-06-01' }),
  rec('a3', 'assets_card', { inventory_number: 'IA-0301', name: 'Accounting software licence', kind: 'intangible', acquisition_cost: '1200000.00', accumulated_depreciation: '400000.00', acquisition_date: '2023-01-10' }),
]

const ln = (n: number, over: Record<string, unknown>) => ({
  line_id: `op${n}`, line_no: n, asset_id: 'a1', quantity: '1.000000000', location_id: 'l1', material_responsible_id: 'e1', actual_user_id: null,
  external_ref_system: 'erp', external_ref_id: `row-${n}`, ...over,
})
const LINES = [
  ln(1, {}),
  ln(2, { asset_id: 'a2', quantity: '4.000000000', actual_user_id: 'e2' }),
  ln(3, { asset_id: 'a2', quantity: '2.000000000', location_id: 'l1', material_responsible_id: 'e2' }),
  ln(4, { asset_id: 'a3', location_id: null, material_responsible_id: 'e2' }),
]
const head = { kind: 'opening', org_unit_id: 'u1', event_time: null, note: 'Opening balances of the Almaty warehouse', external_ref_system: 'erp', external_ref_id: 'OP-2026-01' }
const DOCS: Record<string, Record<string, unknown>> = {
  'op-draft': { id: 'op-draft', state: 'draft', number: null, ...head, lines: LINES },
  'op-noref': { id: 'op-noref', state: 'draft', number: null, ...head, external_ref_system: null, external_ref_id: null, lines: LINES },
  'op-issued': { id: 'op-issued', state: 'issued', number: 'AOP-2026-000001', issued_at: '2026-11-03T09:30:00Z', ...head, lines: LINES },
  'op-posted': {
    id: 'op-posted', state: 'posted', number: 'AOP-2026-000001', issued_at: '2026-11-03T09:30:00Z', posted_at: '2026-11-03T10:00:00Z',
    posted_by: '5c1f0d2e-7a3b-4c4d-8e9f-0a1b2c3d4e5f', ...head, lines: LINES,
  },
  // REQ-970: a draft without the material responsible on its first line, one that holds retired records and
  // one whose line holds no place (the list of the places of the company is empty)
  'op-missing': { id: 'op-missing', state: 'draft', number: null, ...head, lines: [ln(1, { material_responsible_id: '' })] },
  'op-retired': { id: 'op-retired', state: 'draft', number: null, ...head, lines: [ln(1, { location_id: 'l9', material_responsible_id: 'e9' })] },
  'op-noplace': { id: 'op-noplace', state: 'draft', number: null, ...head, lines: [ln(1, { location_id: '' })] },
  'op-empty': { id: 'op-empty', state: 'draft', number: null, ...head, external_ref_system: null, external_ref_id: null, lines: [] },
}
const CHECK = {
  ok: false,
  header: [],
  lines: [
    { line_no: 1, reasons: [], fields: [] },
    { line_no: 2, reasons: ['asset_already_in_register', 'not_linked'], fields: [] },
    { line_no: 3, reasons: ['employee_not_active'], fields: ['material_responsible_id', 'actual_user_id'] },
    { line_no: 4, reasons: ['location_not_allowed'], fields: [] },
  ],
}

/** REQ-970: retired records: the lists do not hold them, the read by id does. */
const RETIRED = [
  rec('l9', 'location_node', { code: 'OLD-R', name: 'Closed store room', active: false }),
  rec('e9', 'org_employee', { code: 'E-001', full_name: 'Dana Omarova', active: false }),
]

const routes: FixtureRoute[] = [
  {
    match: (path, method) => path === '/api/v1/entities/query' && method === 'POST',
    reply: (state, p, body) => {
      const b = (body ?? {}) as { entity_type?: string; filters?: { field: string; op: string; value?: unknown }[] }
      const wanted = b.filters?.length === 1 && b.filters[0]!.field === 'record_id' ? (b.filters[0]!.value as string[]) : []
      const retired = RETIRED.filter((r) => r.entity_type === b.entity_type && wanted.includes(r.record_id))
      if (retired.length > 0) return { status: 200, body: { items: retired, next_cursor: null } }
      if (b.entity_type !== 'assets_card') return baseRoutes[0]!.reply(state, p, body)
      const ids = b.filters?.find((f) => f.field === 'record_id')?.value
      const own = Array.isArray(ids) ? CARDS.filter((r) => ids.includes(r.record_id)) : state === 'empty' ? [] : CARDS
      return { status: 200, body: { items: own, next_cursor: null } }
    },
  },
  {
    match: (path, method) => /\/documents\/op-[a-z]+\/check$/.test(path) && method === 'POST',
    reply: () => ({ status: 200, body: CHECK }),
  },
  {
    match: (path, method) => path.startsWith('/api/v1/modules/assets/documents/op-') && method === 'GET',
    reply: (_s, path) => {
      const doc = DOCS[decodeURIComponent(path.split('/').pop() ?? '')]
      return doc ? { status: 200, body: doc } : { status: 404, body: { error: 'not_found' } }
    },
  },
  ...baseRoutes,
]

/** Harness only: the same server with no place (the picker of the place has nothing to choose). */
const routesNoPlaces: FixtureRoute[] = routes.map((r, i) =>
  i !== 0
    ? r
    : {
        ...r,
        reply: (state, p, body) => {
          const b = (body ?? {}) as { entity_type?: string; filters?: { field: string; value?: unknown }[] }
          const byId = b.filters?.length === 1 && b.filters[0]!.field === 'record_id'
          if (b.entity_type === 'location_node' && !byId) return { status: 200, body: { items: [], next_cursor: null } }
          return r.reply(state, p, body)
        },
      },
)

const AUTH = { session: { token: 'harness', tenant_id: 'harness-tenant' } as unknown as UserSession, isAuthenticated: true } as unknown as AuthContextValue
const ACCESS = {
  status: 'ready' as const,
  info: {
    roles: [], platform_tenant: false,
    permissions: ['AssetsRead', 'AssetsPost', 'AssetsReverse', 'AssetsCardWrite', 'EntitiesRecordsImport', 'EntitiesRecordsExport'],
  },
}
function withOpeningAuth(page: ReactElement): ReactElement {
  return (
    <AuthContext.Provider value={AUTH}>
      <AccessStateProvider state={ACCESS}>
        <>
          {page}
        </>
      </AccessStateProvider>
    </AuthContext.Provider>
  )
}

/** Harness only: the Check button label in every shipped language. */
const CHECK_LABELS = ['Check all lines', 'Проверить все строки', 'Барлық жолдарды тексеру']

const creating = (name: string, extra?: (el: ReactElement) => ReactElement): HarnessScreen => ({
  name, routes, initialPath: '/new?kind=opening', routePattern: '/new', render: () => withOpeningAuth((extra ?? ((e) => e))(<DocumentNewPage />)),
})
const view = (name: string, id: string, extra?: (el: ReactElement) => ReactElement, r: FixtureRoute[] = routes): HarnessScreen => ({
  name, routes: r, initialPath: `/${id}`, routePattern: '/:id', render: () => withOpeningAuth((extra ?? ((e) => e))(<DocumentPage />)),
})

/** REQ-970: a shot cannot click. This opens the line editor of the first line (the lines panel of a document is
 *  narrow on a desktop, so the line by line editor carries the cells) and focuses the field of the cell, so the
 *  list of the picker stands open. Shared by the two line grids of the slice (the opening and the change of kind).
 *
 *  The drive repeats while the field stands: the line editor mounts its cells again when the data of the
 *  document arrives, and a field that is mounted anew shows no list until it is focused again. The click on the
 *  row of the saved lines is slow (every 200 ms): a click per tick keeps the editor flickering between open and
 *  closed, and the shot then finds no editor at all.
 *
 *  The ready signal goes out when the STATE of the picker stands on the screen (the open list, the line
 *  "nothing found" or the line "there is nothing to choose yet."), and the drive goes on for two seconds more:
 *  the tool waits 650 ms after the signal, and the state must stand in the shot. */
export function OpenCellPicker({ field, term, children }: { field: string; term?: string; children: ReactElement }): ReactElement {
  useEffect(() => {
    const release = holdHarnessReady()
    let tries = 0
    let drives = 0
    let held = 0
    let out = false
    const id = window.setInterval(() => {
      tries += 1
      const input = document.querySelector<HTMLInputElement>(`[data-testid$="-${field}-input"]`)
      if (!input) {
        // the line editor of the first line: the row of the saved lines opens it
        if (tries % 10 === 0) document.querySelector<HTMLElement>('[data-testid="line-saved-row"]')?.click()
      } else {
        drives += 1
        // the cell is scrolled into the view of the panel (a late column of the grid stands below the fold)
        if (drives === 1 || drives % 10 === 0) input.scrollIntoView({ block: 'center' })
        input.focus()
        input.click()
        if (term !== undefined) {
          Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value')?.set?.call(input, term)
          input.dispatchEvent(new Event('input', { bubbles: true }))
        }
      }
      // the state of the picker: the open list, the line "nothing found", the line "nothing to choose yet."
      const root = (input?.getAttribute('data-testid') ?? '').replace(/-input$/, '')
      const shown = root !== '' && ['pop', 'no-match', 'empty'].some((s) => document.querySelector(`[data-testid="${root}-${s}"]`) !== null)
      if (shown && !out) {
        out = true
        window.setTimeout(release, 300)
      }
      // the drive goes on for two seconds after the signal (the shot is taken 650 ms later)
      if (out) held += 1
      if ((out && held > 100) || tries > 750) {
        window.clearInterval(id)
        release()
      }
    }, 20)
    return () => {
      window.clearInterval(id)
      release()
    }
  }, [field, term])
  return children
}

/** REQ-970: the open list of a record cell (a shot cannot click): Edit first, then the cell is focused.
 *  `doc` is the document the cell stands in, `routes` the server of the screen, `term` the typed search. */
const cellPicker = (name: string, field: string, over: { term?: string; doc?: string; routes?: FixtureRoute[] } = {}) =>
  view(name, over.doc ?? 'op-draft', (e) => (
    <OpenCellPicker field={field} term={over.term}>
      <ClickButton labels={EDIT_LABELS}>{e}</ClickButton>
    </OpenCellPicker>
  ), over.routes ?? routes)

export const assetsOpeningScreens: HarnessScreen[] = [
  cellPicker('asset-document-op-picker', 'responsible'),
  // The search that matched nothing: the required person cell of a line that holds no person. The list closes
  // (the cell has no empty choice and no value to keep), so the line "nothing found" stands alone under the field.
  cellPicker('asset-document-op-picker-nomatch', 'responsible', { term: 'zzz', doc: 'op-missing' }),
  // The empty list: the place cell of a company that has no places. The line "nothing to choose" stands under it.
  cellPicker('asset-document-op-picker-empty', 'location', { doc: 'op-noplace', routes: routesNoPlaces }),
  view('asset-document-op-retired', 'op-retired', (e) => <ClickButton labels={EDIT_LABELS}>{e}</ClickButton>),
  view('asset-document-op-missing', 'op-missing', (e) => (
    <ClickButton labels={SAVE_LABELS}>
      <ClickButton labels={EDIT_LABELS}>{e}</ClickButton>
    </ClickButton>
  )),
  creating('asset-document-op-new'),
  creating('asset-document-op-errors', (e) => <ClickButton labels={SAVE_LABELS}>{e}</ClickButton>),
  view('asset-document-op-draft', 'op-draft'),
  view('asset-document-op-check', 'op-draft', (e) => <ClickButton labels={CHECK_LABELS}>{e}</ClickButton>),
  view('asset-document-op-edit', 'op-draft', (e) => <ClickButton labels={EDIT_LABELS}>{e}</ClickButton>),
  view('asset-document-op-edit-noref', 'op-noref', (e) => <ClickButton labels={EDIT_LABELS}>{e}</ClickButton>),
  view('asset-document-op-issued', 'op-issued'),
  view('asset-document-op-posted', 'op-posted'),
  view('asset-document-op-empty-lines', 'op-empty'),
  // T-5604: the draft with no line at all, in edit: the saved lines of the panel are narrow, so the
  // editor draws them one by one and the list says "No lines yet" (the blank line is not a saved line).
  view('asset-document-op-empty-edit', 'op-empty', (e) => <ClickButton labels={EDIT_LABELS}>{e}</ClickButton>),
]
