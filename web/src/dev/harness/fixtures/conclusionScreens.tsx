/** BP-STOCK-57 slices S4 and S5 harness screens: the conclusions register and panel states for screenshots. */
import { useEffect } from 'react'
import { AuthContext, type AuthContextValue } from '@/auth/AuthContext'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import { ConclusionsPageHarness } from '@/modules/stock/conclusions/ConclusionsPage'
import type { ConclusionRow, ConclusionView } from '@/modules/stock/conclusions/conclusions.api'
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
const access = (...permissions: string[]) => ({ status: 'ready' as const, info: { roles: [], platform_tenant: false, permissions } })
const READ = access('StockRead')
const WRITE = access('StockRead', 'StockPost', 'StockReverse')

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
const VIEW: ConclusionView = {
  ...ROWS[0], history: [
    { action: 'registered', at: '2026-01-10T09:40:00Z', actor_name: 'Aigerim S.' },
    { action: 'created', at: '2026-01-10T09:12:00Z', actor_name: 'Aigerim S.' },
  ], issued_by: 'Комитет промышленности', note: 'Насосы для поставки в Омск',
  items: [
    { id: 'i1', code: 'PMP-100', name: 'Насос центробежный НЦ-100', unit: 'шт', active: true },
    { id: 'i2', code: 'PMP-200', name: 'Насос погружной / Батырмалы сорғы', unit: 'шт', active: false },
  ],
}

const masters: FixtureRoute = {
  match: (p, m) => p === '/api/v1/entities/query' && m === 'POST',
  reply: () => ({ status: 200, body: { items: [], next_cursor: null } }),
}
function api(rows: ConclusionRow[], total = rows.length, status = 200, view = VIEW): FixtureRoute {
  return {
    match: (p, m) => p.startsWith('/api/v1/modules/stock/conclusions') && m === 'GET',
    reply: (_s, p) =>
      status !== 200
        ? { status, body: { type: 'about:blank', title: 'x', status } }
        : { status, body: p.startsWith('/api/v1/modules/stock/conclusions/') ? view : { rows, total, page: 1, limit: 50 } },
  }
}
type Props = Parameters<typeof ConclusionsPageHarness>[0] & { pressSave?: boolean }
/** Presses the form's Save once it is drawn, so the capture shows the refusal the fixture's PUT answers. */
function PressSave() {
  useEffect(() => {
    const timer = setInterval(() => {
      const save = document.querySelector<HTMLButtonElement>('[data-testid="conclusion-form"] button[type="submit"]')
      if (!save) return
      clearInterval(timer)
      save.click()
    }, 50)
    return () => clearInterval(timer)
  }, [])
  return null
}
const screen = (name: string, routes: FixtureRoute[], id = '', props: Props = {}, state = READ): HarnessScreen => ({
  name: `stock-conclusions-${name}`,
  routes: [masters, ...routes],
  initialPath: `/admin/stock/conclusions${id}`,
  routePattern: '/admin/stock/conclusions/:id?',
  render: () => (
    <AuthContext.Provider value={SESSION}>
      <AccessStateProvider state={state}><div className="lf-host"><ConclusionsPageHarness {...props} />{props.pressSave && <PressSave />}</div></AccessStateProvider>
    </AuthContext.Provider>
  ),
})

const DRAFT: ConclusionView = { ...VIEW, state: 'draft', validity: null, history: VIEW.history?.slice(1) }
const refusedSave: FixtureRoute = {
  match: (_p, m) => m === 'PUT',
  reply: () => ({ status: 422, body: { type: 'about:blank', title: 'x', status: 422, reason: 'validity_order', field: 'valid_to' } }),
}

/** BP-STOCK-59 / X4 slice X2: the files kept with the conclusion (the Documents tab). */
const FILES_PATH = '/api/v1/modules/stock/conclusions/c17/attachments'
const FILE_ROWS = [
  { id: 'f1', position: 1, is_main: true, file_name: 'conclusion-KZ-17.pdf', content_type: 'application/pdf', byte_size: 2411724, inserted_at: '2026-01-10T09:40:00Z', uploaded_by: 'u1', uploaded_by_label: 'Aigerim S.' },
  { id: 'f2', position: 2, is_main: false, file_name: 'annex-1.png', content_type: 'image/png', byte_size: 351234, inserted_at: '2026-01-12T11:05:00Z', uploaded_by: 'u2', uploaded_by_label: 'Daniyar K.' },
]
const filesRoute = (over: Record<string, unknown> = {}, status = 200): FixtureRoute => ({
  match: (p, m) => p === FILES_PATH && m === 'GET',
  reply: () =>
    status !== 200
      ? { status, body: { type: 'about:blank', title: 'x', status } }
      : { status: 200, body: { conclusion_id: 'c17', state: 'draft', attachments: FILE_ROWS, can_write: true, limits: { max_files: 5, max_bytes: 10485760 }, ...over } },
})

export const conclusionScreens: HarnessScreen[] = [
  screen('new', [api(ROWS)], '/new', {}, WRITE),
  screen('draft', [api(ROWS, 5, 200, DRAFT)], '/c17', {}, WRITE),
  screen('refused', [refusedSave, api(ROWS, 5, 200, DRAFT)], '/c17', { pressSave: true }, WRITE),
  screen('delete', [api(ROWS, 5, 200, DRAFT)], '/c17', { initialDialog: 'delete' }, WRITE),
  screen('registered', [api(ROWS)], '/c17', {}, WRITE),
  screen('edit-note', [api(ROWS)], '/c17', { initialEditing: true }, WRITE),
  screen('cancel', [api(ROWS)], '/c17', { initialDialog: 'cancel' }, WRITE),
  screen('cancelled', [api(ROWS, 5, 200, { ...VIEW, state: 'cancelled', validity: null, cancel_reason: 'Ошибка в коде ТН ВЭД' })], '/c17', {}, WRITE),
  screen('history', [api(ROWS)], '/c17', { initialTab: 'history' }, WRITE),
  screen('documents', [filesRoute(), api(ROWS, 5, 200, DRAFT)], '/c17', { initialTab: 'documents' }, WRITE),
  screen('documents-empty', [filesRoute({ attachments: [] }), api(ROWS, 5, 200, DRAFT)], '/c17', { initialTab: 'documents' }, WRITE),
  screen('documents-error', [filesRoute({}, 500), api(ROWS, 5, 200, DRAFT)], '/c17', { initialTab: 'documents' }, WRITE),
  screen('documents-loading', [{ ...filesRoute(), pending: true }, api(ROWS, 5, 200, DRAFT)], '/c17', { initialTab: 'documents' }, WRITE),
  screen('documents-registered', [filesRoute({ state: 'registered' }), api(ROWS)], '/c17', { initialTab: 'documents' }, WRITE),
  screen('first-use', [api([])], '', {}, WRITE),
  screen('list', [api(ROWS)], '', { autoSelect: false }),
  screen('open', [api(ROWS)], '/c17'),
  screen('items', [api(ROWS)], '/c17', { initialTab: 'items' }),
  screen('paged', [api(ROWS, 137)], '', { autoSelect: false }),
  screen('empty', [api([])]),
  screen('no-match', [api([])], '', { initialSearch: '9999' }),
  screen('loading', [{ ...api([]), pending: true }]),
  screen('error', [api([], 0, 500)]),
  screen('no-access', [api([], 0, 404)]),
  screen('not-found-record', [{ match: (p, m) => p === '/api/v1/modules/stock/conclusions/c17' && m === 'GET', reply: () => ({ status: 404, body: { type: 'about:blank', title: 'x', status: 404 } }) }, api(ROWS)], '/c17'),
]
