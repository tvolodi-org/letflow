/** Harness fixtures of the codes module (task S4): the Codes page with the invented codes and targets, served
 *  through the generic query route. Four screens: the list, the list with a row open, the assignment of a code
 *  and the receiving of one. Invented data only. */
import { AuthContext, type AuthContextValue } from '@/auth/AuthContext'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import type { AccessState } from '@/auth/access/types'
// The harness renders a module's screen directly (it needs the screen's `initial` preset, which the route does
// not carry); the module boundary rule is about modules importing each other, not about this dev-only file.
import CodesPage, { type CodesInitial } from '@/modules/codes/CodesPage'
import type { FixtureRoute, HarnessScreen } from '../types'

/** Codes screen (task S4): invented codes and targets, served through the generic query route. */
type Rec = { record_id: string; entity_type: string; field_values: Record<string, unknown>; deleted: boolean; entity_def_version: string; last_event_global_seq: number }
const rec = (id: string, type: string, fields: Record<string, unknown>): Rec => ({
  record_id: id,
  entity_type: type,
  field_values: { active: true, ...fields },
  deleted: false,
  entity_def_version: '1',
  last_event_global_seq: 1,
})
const CODE_DATA: Record<string, Rec[]> = {
  code_tag: [
    rec('c1', 'code_tag', { value: 'E280116061B9D57E00000001', kind: 'epc', status: 'assigned' }),
    rec('c2', 'code_tag', { value: 'E2801160200074A1B2C30001', kind: 'tid', status: 'not_assigned' }),
    rec('c3', 'code_tag', { value: 'GATEA-BC-0001', kind: 'barcode', status: 'assigned' }),
    rec('c4', 'code_tag', { value: 'GATEA-BC-0002', kind: 'barcode', status: 'not_assigned' }),
    rec('c5', 'code_tag', { value: 'GATEA-QR-0001', kind: 'qr', status: 'assigned' }),
    rec('c6', 'code_tag', { value: 'GATEA-BC-0003', kind: 'barcode', status: 'retired' }),
  ],
  location_node: [
    rec('l1', 'location_node', { code: 'WHGATEA-A-01', name: 'Rack 01' }),
    rec('l2', 'location_node', { code: 'WHGATEA-A-02', name: 'Rack 02' }),
  ],
  catalog_item: [rec('i1', 'catalog_item', { code: 'ITM-0042', name: 'Laptop Dell Latitude 5440' })],
  catalog_lot: [rec('t1', 'catalog_lot', { code: 'GATEA-M-2611', name: 'Milk 2.5% 1 l' })],
  code_assignment: [
    rec('a1', 'code_assignment', { code_id: 'c1', target_type: 'catalog_item', target_id: 'i1', assigned_at: '2026-11-03T10:42:00Z' }),
    rec('a2', 'code_assignment', { code_id: 'c3', target_type: 'catalog_lot', target_id: 't1', assigned_at: '2026-11-02T15:58:00Z' }),
    rec('a3', 'code_assignment', { code_id: 'c5', target_type: 'location_node', target_id: 'l1', assigned_at: '2026-11-02T15:57:00Z' }),
    rec('a4', 'code_assignment', {
      code_id: 'c1', target_type: 'location_node', target_id: 'l2',
      assigned_at: '2026-10-20T09:00:00Z', released_at: '2026-11-03T10:30:00Z',
    }),
  ],
}

type Clause = { field: string; op: string; value?: unknown }
function queryCodes(state: string, body: unknown) {
  const b = (body ?? {}) as { entity_type?: string; filters?: Clause[] }
  if (state === 'empty') return { status: 200, body: { items: [], next_cursor: null } }
  const items = (CODE_DATA[b.entity_type ?? ''] ?? []).filter((r) =>
    (b.filters ?? []).every((f) => {
      if (f.field === 'released_at' && f.op === 'is_null') return r.field_values['released_at'] === undefined
      if (f.op === 'eq' && f.field !== 'deleted') return r.field_values[f.field] === f.value
      return true
    }),
  )
  return { status: 200, body: { items, next_cursor: null } }
}

export const codesRoutes: FixtureRoute[] = [{ match: (path: string) => path === '/api/v1/entities/query', reply: (state: Parameters<FixtureRoute['reply']>[0], _path: string, body?: unknown) => queryCodes(state, body) }]
/** A signed-in stand-in: the harness has no login. Only `session.tenant_id` (a cache key part) is read. */
const harnessAuth = {
  session: { tenant_id: 'harness-tenant' },
  isAuthenticated: true,
  isLoading: false,
  loginSource: null,
  login: async () => undefined,
  logout: () => undefined,
  setSession: () => undefined,
  switchTenant: async () => 'ok',
  switchingToTenantSlug: null,
} as unknown as AuthContextValue
/** The codes screens of the harness: the writer of the codes (REQ-780: the screen and its label button are
 *  opened by CodesRead, so a screen that shows the ticks and the label button holds CodesRead too). */
const withWrite: AccessState = { status: 'ready', info: { roles: [], platform_tenant: false, permissions: ['CodesWrite', 'CodesRead'] } }

function codesScreen(name: string, initial?: CodesInitial): HarnessScreen {
  return {
    name,
    routes: codesRoutes,
    render: ({ lang }) => (
      <AuthContext.Provider value={harnessAuth}>
        <AccessStateProvider state={withWrite}>
          <>
            <CodesPage locale={lang} initial={initial} />
          </>
        </AccessStateProvider>
      </AuthContext.Provider>
    ),
  }
}

export const codesModuleScreens: HarnessScreen[] = [
  codesScreen('codes'),
  codesScreen('codes-detail', { selectedId: 'c1' }),
  codesScreen('codes-assign', { assignId: 'c2' }),
  codesScreen('codes-receive', { receive: true }),
]
