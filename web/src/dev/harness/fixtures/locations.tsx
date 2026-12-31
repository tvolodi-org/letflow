/** Harness fixtures of the locations screens (task T-1172, style S3). Invented data only. The query route answers
 *  by entity type and honours the `active` and equality filters the screens send; `empty` answers no rows. */
import { useEffect, type ReactElement } from 'react'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import { accessState } from '@/auth/access/fixtures'
import type { AccessState } from '@/auth/access/types'
import { AuthContext, type AuthContextValue } from '@/auth/AuthContext'
import LocationLinksPage from '@/modules/locations/LocationLinksPage'
import LocationTreePage from '@/modules/locations/LocationTreePage'
import type { EntityRecord, UserSession } from '@/types/api'
import type { FixtureRoute, HarnessScreen } from '../types'

function rec(id: string, type: string, fields: Record<string, unknown>): EntityRecord {
  return {
    record_id: id,
    entity_type: type,
    field_values: { active: true, ...fields },
    deleted: false,
    entity_def_version: '1',
    last_event_global_seq: 1,
  }
}

const node = (id: string, code: string, name: string, extra: Record<string, unknown> = {}) =>
  rec(id, 'location_node', { code, name, node_kind: 'zone', ...extra })

const NODES: EntityRecord[] = [
  node('n-wh', 'WH-ALA', 'Almaty central warehouse', { node_kind: 'warehouse', location_type: 'custody' }),
  node('n-rcv', 'WH-ALA-RCV', 'Receiving dock', { parent_id: 'n-wh', location_type: 'receiving', address: 'RCV' }),
  node('n-a', 'WH-ALA-A', 'Zone A: fast moving goods and consumables', { parent_id: 'n-wh', location_type: 'pick' }),
  node('n-a1', 'WH-ALA-A-01', 'Rack 01', { parent_id: 'n-a', node_kind: 'rack', segment: '01', address: 'A-01' }),
  node('n-a101', 'WH-ALA-A-01-01', 'Bin 01', { parent_id: 'n-a1', node_kind: 'bin', segment: '01', address: 'A-01-01' }),
  node('n-a102', 'WH-ALA-A-01-02', 'Bin 02', { parent_id: 'n-a1', node_kind: 'bin', segment: '02', address: 'A-01-02' }),
  node('n-q', 'WH-ALA-QRN', 'Quarantine', { parent_id: 'n-wh', location_type: 'quarantine' }),
  node('n-old', 'WH-ALA-OLD', 'Old yard (closed)', { parent_id: 'n-wh', location_type: 'outdoor', active: false }),
  node('n-ast', 'WH-AST', 'Astana depot', { node_kind: 'warehouse', location_type: 'custody' }),
]
const UNITS: EntityRecord[] = [
  rec('u-ho', 'org_unit', { code: 'GATEA-OU-HO', name: 'Head office' }),
  rec('u-wh', 'org_unit', { code: 'GATEA-OU-WH', name: 'Warehouse team', parent: 'u-ho' }),
  rec('u-it', 'org_unit', { code: 'GATEA-OU-IT', name: 'IT department', parent: 'u-ho' }),
]
const LINKS: EntityRecord[] = [
  rec('k-1', 'location_org_unit_link', { org_unit_id: 'u-wh', location_id: 'n-wh' }),
  rec('k-2', 'location_org_unit_link', { org_unit_id: 'u-wh', location_id: 'n-rcv' }),
  rec('k-3', 'location_org_unit_link', { org_unit_id: 'u-wh', location_id: 'n-a1' }),
]

type Clause = { field: string; op: string; value?: unknown }

function answer(state: string, body: unknown) {
  const b = (body ?? {}) as { entity_type?: string; filters?: Clause[] }
  const all = b.entity_type === 'location_node' ? NODES : b.entity_type === 'org_unit' ? UNITS : LINKS
  const filters = b.filters ?? []
  const onlyActive = filters.some((f) => f.field === 'active' && f.value === true)
  const eqs = filters.filter((f) => f.op === 'eq' && f.field !== 'active' && f.field !== 'deleted')
  const items =
    state === 'empty'
      ? []
      : all.filter(
          (r) => (!onlyActive || r.field_values['active'] === true) && eqs.every((f) => r.field_values[f.field] === f.value),
        )
  return { status: 200, body: { items, next_cursor: null } }
}

const routes: FixtureRoute[] = [
  { match: (path, method) => path === '/api/v1/entities/query' && method === 'POST', reply: (state, _path, body) => answer(state, body) },
  // a write answers an empty object so a click in the harness does not fail
  { match: (path, method) => path.startsWith('/api/v1/modules/locations/') && method !== 'GET', reply: () => ({ status: 200, body: {} }) },
]

/** REQ-766: the end of the freeze of the harness place, two hours from now (the mark is shown while the
 *  freeze is in force, so the end must lie ahead). */
const FREEZE_UNTIL = new Date(Date.now() + 2 * 3_600_000).toISOString()

/** REQ-766: the routes of the screens that show the Frozen mark: the modules of the tenant (the stock module
 *  is installed) and the frozen list of the stock module (one place is held by a count). */
const frozenRoutes: FixtureRoute[] = [
  ...routes,
  {
    match: (path, method) => path === '/api/v1/me/modules' && method === 'GET',
    reply: () => ({ status: 200, body: { installed_modules: [{ module_id: 'stock', version: '1.0.0' }] } }),
  },
  {
    match: (path, method) => path === '/api/v1/modules/stock/frozen-locations' && method === 'GET',
    reply: () => ({
      status: 200,
      body: {
        rows: [
          {
            location_id: 'n-a',
            org_unit_id: 'u-wh',
            count_order_id: 'count-1',
            count_number: 'CNT-0001',
            freeze_until: FREEZE_UNTIL,
          },
        ],
        next_cursor: null,
      },
    }),
  },
]

const AUTH = {
  session: { token: 'harness', tenant_id: 'harness-tenant' } as unknown as UserSession,
  isAuthenticated: true,
} as unknown as AuthContextValue

function withAuth(page: ReactElement): ReactElement {
  // the same frame the app shell gives a page: .lf-content is the padded, gapped column
  return (
    <AuthContext.Provider value={AUTH}>
      <>
        {page}
      </>
    </AuthContext.Provider>
  )
}

/** A session that may create the missing org unit and place: the empty state then shows the two links (REQ-959). */
const WRITER: AccessState = {
  status: 'ready',
  info: { roles: [], platform_tenant: false, permissions: ['LocationsWrite', 'OrgStructureWrite'] },
}

/** Clicks the create action once it is on screen: the create form shows the permanent-value line (T-5125). */
function OpenCreate() {
  useEffect(() => {
    let frame = 0
    let tries = 0
    const tick = () => {
      const b = document.querySelector<HTMLElement>('[data-testid="loc-create"]')
      if (b) b.click()
      else if (tries++ < 120) frame = requestAnimationFrame(tick)
    }
    frame = requestAnimationFrame(tick)
    return () => cancelAnimationFrame(frame)
  }, [])
  return null
}

/** REQ-969: presses the action that opens the move dialog of the selected place. */
function OpenMove() {
  useEffect(() => {
    let frame = 0
    let tries = 0
    let pressed = false
    const tick = () => {
      if (!pressed) {
        const b = document.querySelector<HTMLElement>('[data-testid="loc-move-open"]')
        if (b) {
          b.click()
          pressed = true
        }
      }
      if (!pressed && tries++ < 600) frame = requestAnimationFrame(tick)
    }
    frame = requestAnimationFrame(tick)
    return () => cancelAnimationFrame(frame)
  }, [])
  return null
}

/** REQ-969: opens the list of a picker the way a person does, by its focus; a `term` is typed into it,
 *  so the capture shows the list of the records or the state of "nothing found". */
function OpenPicker({ name, term }: { name: string; term?: string }) {
  useEffect(() => {
    let frame = 0
    let tries = 0
    const tick = () => {
      const input = document.querySelector<HTMLInputElement>(`[data-testid="loc-field-${name}-input"]`)
      if (input && !input.disabled) {
        input.focus()
        input.click()
        if (term !== undefined) {
          Object.getOwnPropertyDescriptor(window.HTMLInputElement.prototype, 'value')?.set?.call(input, term)
          input.dispatchEvent(new Event('input', { bubbles: true }))
        }
        return
      }
      if (tries++ < 600) frame = requestAnimationFrame(tick)
    }
    frame = requestAnimationFrame(tick)
    return () => cancelAnimationFrame(frame)
  }, [name, term])
  return null
}

export const locationsScreens: HarnessScreen[] = [
  {
    name: 'locations-create',
    routes,
    render: () => withAuth(<><LocationTreePage /><OpenCreate /></>),
  },
  { name: 'locations', routes, render: () => withAuth(<LocationTreePage />) },
  { name: 'locations-detail', routes, render: () => withAuth(<LocationTreePage initialSelectedId="n-a" />) },
  // REQ-969: the list of the parent picker open, and a term that matches nothing.
  {
    name: 'locations-picker-open',
    routes,
    render: () => withAuth(<><LocationTreePage /><OpenCreate /><OpenPicker name="parent_id" /></>),
  },
  {
    name: 'locations-picker-nomatch',
    routes,
    render: () => withAuth(<><LocationTreePage /><OpenCreate /><OpenPicker name="parent_id" term="zzz" /></>),
  },
  // REQ-969: the move dialog of a place, and the list of its new parent open above the dialog.
  {
    name: 'locations-move',
    routes,
    render: () => withAuth(<><LocationTreePage initialSelectedId="n-a" /><OpenMove /></>),
  },
  {
    name: 'locations-move-picker',
    routes,
    render: () => withAuth(<><LocationTreePage initialSelectedId="n-a" /><OpenMove /><OpenPicker name="move_to" /></>),
  },
  {
    name: 'location-links-writer',
    routes,
    render: () => <AccessStateProvider state={WRITER}>{withAuth(<LocationLinksPage />)}</AccessStateProvider>,
  },
  { name: 'location-links', routes, render: () => withAuth(<LocationLinksPage initialUnitId="u-wh" />) },
  // REQ-969: the list of the end of a link open.
  {
    name: 'location-links-picker',
    routes,
    render: () => withAuth(<><LocationLinksPage initialUnitId="u-wh" /><OpenPicker name="add" /></>),
  },
  // REQ-766: the tree with a place a count holds (the Frozen mark on its row) and the detail of that place
  // (the banner under the header). The storekeeper holds StockRead, so the frozen list is read.
  {
    name: 'locations-frozen',
    routes: frozenRoutes,
    render: () => <AccessStateProvider state={accessState('storekeeper')}>{withAuth(<LocationTreePage />)}</AccessStateProvider>,
  },
  {
    name: 'locations-frozen-detail',
    routes: frozenRoutes,
    render: () => <AccessStateProvider state={accessState('storekeeper')}>{withAuth(<LocationTreePage initialSelectedId="n-a" />)}</AccessStateProvider>,
  },
]

/** The query routes used by the locations screens, exported so shell-based e2e fixtures can reuse the data. */
export const locationsDataRoutes: FixtureRoute[] = routes
