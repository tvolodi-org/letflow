/** BP-STOCK-57 slice S4 harness screens: the conclusions register states for screenshots. */
import { AuthContext, type AuthContextValue } from '@/auth/AuthContext'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import { ConclusionsPageHarness } from '@/modules/stock/conclusions/ConclusionsPage'
import type { ConclusionRow } from '@/modules/stock/conclusions/conclusions.api'
import type { UserSession } from '@/types/api'
import type { FixtureRoute, HarnessScreen } from '../types'

const SESSION = {
  session: { token: 'harness', tenant_id: 'harness-tenant', tenant_slug: 'demo', display_name: 'Aigerim S.', tenant_display_name: 'Demo Holding', tenant_type: 'production' } as unknown as UserSession,
  isAuthenticated: true,
  isLoading: false,
  loginSource: null,
  login: () => {},
  logout: () => {},
  setSession: () => {},
} as unknown as AuthContextValue
const READ = { status: 'ready' as const, info: { roles: [], platform_tenant: false, permissions: ['StockRead'] } }

const row = (n: number, over: Partial<ConclusionRow>): ConclusionRow => ({
  id: `c${n}`, number: `KZ-${n}`, conclusion_date: '2026-01-10', name: `KZ-${n} от 10.01.2026`, kind: 'export', tnved_code: '8413709900',
  valid_from: '2026-01-10', valid_to: '2027-01-05', state: 'registered', validity: 'ending', item_count: 2, ...over,
})
const ROWS = [
  row(17, {}),
  row(18, { kind: 'import', tnved_code: '8481', valid_to: '2027-09-30', validity: 'valid', item_count: 12 }),
  row(19, { valid_from: '2027-03-01', valid_to: '2028-02-29', validity: 'not_yet_valid', item_count: 1 }),
  row(12, { valid_to: '2026-11-30', validity: 'expired', item_count: 4 }),
  row(20, { kind: 'import', state: 'draft', validity: null, item_count: 0 }),
]
const VIEW = {
  ...ROWS[0], issued_by: 'Комитет промышленности', note: 'Насосы для поставки в Омск',
  items: [
    { id: 'i1', code: 'PMP-100', name: 'Насос центробежный НЦ-100', unit: 'шт', active: true },
    { id: 'i2', code: 'PMP-200', name: 'Насос погружной / Батырмалы сорғы', unit: 'шт', active: false },
  ],
}

const masters: FixtureRoute = {
  match: (p, m) => p === '/api/v1/entities/query' && m === 'POST',
  reply: () => ({ status: 200, body: { items: [], next_cursor: null } }),
}
function api(rows: ConclusionRow[], total = rows.length, status = 200): FixtureRoute {
  return {
    match: (p, m) => p.startsWith('/api/v1/modules/stock/conclusions') && m === 'GET',
    reply: (_s, p) =>
      status !== 200
        ? { status, body: { type: 'about:blank', title: 'x', status } }
        : { status, body: p.startsWith('/api/v1/modules/stock/conclusions/') ? VIEW : { rows, total, page: 1, limit: 50 } },
  }
}
const screen = (name: string, routes: FixtureRoute[], id = '', props: { initialSearch?: string; initialTab?: string; autoSelect?: boolean } = {}): HarnessScreen => ({
  name: `stock-conclusions-${name}`,
  routes: [masters, ...routes],
  initialPath: `/admin/stock/conclusions${id}`,
  routePattern: '/admin/stock/conclusions/:id?',
  render: () => (
    <AuthContext.Provider value={SESSION}>
      <AccessStateProvider state={READ}><div className="lf-host"><ConclusionsPageHarness {...props} /></div></AccessStateProvider>
    </AuthContext.Provider>
  ),
})

export const conclusionScreens: HarnessScreen[] = [
  screen('list', [api(ROWS)], '', { autoSelect: false }),
  screen('open', [api(ROWS)], '/c17'),
  screen('items', [api(ROWS)], '/c17', { initialTab: 'items' }),
  screen('paged', [api(ROWS, 137)], '', { autoSelect: false }),
  screen('empty', [api([])]),
  screen('no-match', [api([])], '', { initialSearch: '9999' }),
  screen('loading', [{ ...api([]), pending: true }]),
  screen('error', [api([], 0, 500)]),
  screen('no-access', [api([], 0, 404)]),
]
