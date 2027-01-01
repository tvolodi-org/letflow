/** BP-STOCK-56 part 2 harness screens: the low-stock screen states for screenshots.
 *  States: list (below only, first row open), all (both pills), reader (StockRead only), new (New minimum panel),
 *  empty-below, empty-none, loading, error, no-access. */
import { AuthContext, type AuthContextValue } from '@/auth/AuthContext'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import { LowStockPageHarness } from '@/modules/stock/lowStock/LowStockPage'
import type { MinimumRow } from '@/modules/stock/lowStock/lowStock.api'
import type { EntityRecord, UserSession } from '@/types/api'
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
  catalog_item: [rec('i1', 'catalog_item', { name: 'Перчатки защитные (L)' }), rec('i2', 'catalog_item', { name: 'Коробка картонная A4' })],
  location_node: [rec('l1', 'location_node', { name: 'Стеллаж A-01' }), rec('l2', 'location_node', { name: 'Стеллаж B-02' })],
}
const SESSION = {
  session: { token: 'harness', tenant_id: 'harness-tenant', tenant_slug: 'demo', display_name: 'Aigerim S.', tenant_display_name: 'Demo Holding', tenant_type: 'production' } as unknown as UserSession,
  isAuthenticated: true,
  isLoading: false,
  loginSource: null,
  login: () => {},
  logout: () => {},
  setSession: () => {},
} as unknown as AuthContextValue
const POST = { status: 'ready' as const, info: { roles: [], platform_tenant: false, permissions: ['StockRead', 'StockPost'] } }
const READ = { status: 'ready' as const, info: { roles: [], platform_tenant: false, permissions: ['StockRead'] } }

const row = (n: number, over: Partial<MinimumRow>): MinimumRow => ({
  id: `m${n}`, sku: `i${n}`, item_code: `ITM-${n}`, item_name: `Item ${n}`, location: 'l1', location_code: 'A-01', location_name: 'Shelf A-01',
  minimum: '10', on_hand: '4', shortfall: '6', below: true, updated_at: '2026-12-01T05:00:00Z', ...over,
})
const ROWS: MinimumRow[] = [
  row(1, { item_name: 'Перчатки защитные (L) / Қорғаныш қолғаптары үлкен өлшем' }),
  row(2, { item_code: 'BOX-A4', item_name: 'Коробка картонная A4', location_code: 'B-02', location_name: 'Стеллаж B-02', minimum: '200', on_hand: '150', shortfall: '50' }),
  row(3, { item_code: 'TAPE-50', item_name: 'Скотч 50мм', minimum: '5', on_hand: '30', shortfall: '0', below: false }),
  row(4, { item_code: null, item_name: null, location_code: null, location_name: null, minimum: '1', on_hand: '0', shortfall: '1' }),
]

const entities: FixtureRoute = {
  match: (p, m) => p === '/api/v1/entities/query' && m === 'POST',
  reply: (_s, _p, body) => ({ status: 200, body: { items: MASTERS[(body as { entity_type?: string } | undefined)?.entity_type ?? ''] ?? [], next_cursor: null } }),
}
function minimums(rows: MinimumRow[], status = 200): FixtureRoute {
  return {
    match: (p, m) => p === '/api/v1/modules/stock/minimums' && m === 'GET',
    reply: () =>
      status === 200
        ? { status, body: { rows, cutoff_seq: 4812, count: rows.length } }
        : { status, body: { type: 'about:blank', title: 'x', status } },
  }
}
const put: FixtureRoute = {
  match: (p, m) => p === '/api/v1/modules/stock/minimums' && m === 'PUT',
  reply: () => ({ status: 200, body: { id: 'm9' } }),
}
const wrap = (access: typeof POST, el: React.ReactElement) => (
  <AuthContext.Provider value={SESSION}>
    <AccessStateProvider state={access}><div className="lf-host">{el}</div></AccessStateProvider>
  </AuthContext.Provider>
)
// the page opens with "below only" on, so the list state shows the below rows; the harness answers the same rows to both
// filters, so the all-state differs only by the OK row being returned (the route answers the full set)
const belowRows = ROWS.filter((r) => r.below)

export const lowStockScreens: HarnessScreen[] = [
  // T-5636: the list with no row open (a phone shows the list, not the panel of a row).
  { name: 'stock-low-phone', routes: [entities, minimums(belowRows), put], render: () => wrap(POST, <LowStockPageHarness />) },
  { name: 'stock-low-list', routes: [entities, minimums(belowRows), put], render: () => wrap(POST, <LowStockPageHarness initialSelectedId="m1" />) },
  { name: 'stock-low-all', routes: [entities, minimums(ROWS), put], render: () => wrap(POST, <LowStockPageHarness initialSelectedId="m3" />) },
  { name: 'stock-low-reader', routes: [entities, minimums(belowRows)], render: () => wrap(READ, <LowStockPageHarness initialSelectedId="m1" />) },
  { name: 'stock-low-new', routes: [entities, minimums(belowRows), put], render: () => wrap(POST, <LowStockPageHarness initialCreating />) },
  { name: 'stock-low-empty-below', routes: [entities, minimums([])], render: () => wrap(POST, <LowStockPageHarness />) },
  { name: 'stock-low-loading', routes: [{ ...minimums([]), pending: true }, entities], render: () => wrap(POST, <LowStockPageHarness />) },
  { name: 'stock-low-error', routes: [entities, minimums([], 500)], render: () => wrap(POST, <LowStockPageHarness />) },
  { name: 'stock-low-no-access', routes: [entities, minimums([], 404)], render: () => wrap(READ, <LowStockPageHarness />) },
]
