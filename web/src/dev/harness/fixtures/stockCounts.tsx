/** Harness fixtures of the count screens (task T-1268, REQ-702). Invented data only. */
import { useEffect, type ReactElement } from 'react'
import { AuthContext, type AuthContextValue } from '@/auth/AuthContext'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import CountsPage from '@/modules/stock/counts/CountsPage'
import { StockIntlProvider } from '@/modules/stock/StockIntlProvider'
import { CountOrderForm } from '@/modules/stock/counts/CountOrderForm'
import type { CountOrder } from '@/modules/stock/counts/counts.api'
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
  org_unit: [rec('u1', 'org_unit', { name: 'Central warehouse' })],
  org_employee: [
    rec('e1', 'org_employee', { full_name: 'Aigerim Sarsenova' }),
    rec('e2', 'org_employee', { full_name: 'Marat Kenzhebekov' }),
    rec('e3', 'org_employee', { full_name: 'Dana Serikova' }),
  ],
  location_node: [rec('l1', 'location_node', { name: 'Hall A, shelf 1' }), rec('l2', 'location_node', { name: 'Receiving dock' })],
  catalog_item: [rec('i1', 'catalog_item', { name: 'Safety helmet' }), rec('i2', 'catalog_item', { name: 'Laptop 14 inch, aluminium case' })],
  catalog_uom: [rec('m1', 'catalog_uom', { name: 'pcs' })],
  catalog_lot: [rec('t1', 'catalog_lot', { code: 'LOT-2026-001', item_id: 'i2' })],
}

const ORDERS = [
  { id: 'c1', number: 'CNT-0001', org_unit_id: 'u1', kind: 'full', status: 'draft', planned_start: '2026-11-10T04:00:00Z', planned_end: '2026-11-11T12:00:00Z', chair_employee_id: 'e1', member_employee_ids: ['e2', 'e3'], location_ids: ['l1', 'l2'], note: 'Year-end count' },
  { id: 'c2', number: 'CNT-0002', org_unit_id: 'u1', kind: 'selective', status: 'counting', planned_start: '2026-11-03T04:00:00Z', planned_end: '2026-11-04T12:00:00Z', chair_employee_id: 'e1', member_employee_ids: ['e2'], location_ids: ['l1'], note: null, issued_at: '2026-11-02T08:00:00Z', freeze_locations: true, freeze_state: 'active', freeze_until: '2026-11-03T09:00:00Z' },
  { id: 'c3', number: 'CNT-0003', org_unit_id: 'u1', kind: 'full', status: 'counted', planned_start: '2026-10-20T04:00:00Z', planned_end: '2026-10-21T12:00:00Z', chair_employee_id: 'e2', member_employee_ids: [], location_ids: ['l2'], note: null },
]
const LINES = [
  { line_no: 1, kind: 'stock', location_id: 'l1', catalog_item_id: 'i1', catalog_lot_id: null, responsible_employee_id: 'e1', unit_ref: 'm1', book_quantity: '40.000', counted_quantity: '38' },
  { line_no: 2, kind: 'stock', location_id: 'l1', catalog_item_id: 'i2', catalog_lot_id: 't1', responsible_employee_id: null, unit_ref: 'm1', book_quantity: '12.000', counted_quantity: null },
  { line_no: 3, kind: 'surplus', location_id: 'l2', catalog_item_id: 'i1', catalog_lot_id: null, responsible_employee_id: null, unit_ref: 'm1', book_quantity: null, counted_quantity: '2' },
]
const ENTRIES = [
  { entry_no: 2, line_no: 3, method: 'typed', quantity_before: null, quantity_after: '2', entered_by: 'aigerim', entered_at: '2026-11-03T05:10:00Z' },
  { entry_no: 1, line_no: 1, method: 'typed', quantity_before: null, quantity_after: '38', entered_by: 'aigerim', entered_at: '2026-11-03T05:02:00Z' },
]

/** REQ-968: the masters of the picker screens carry a code and a name each (the shared picker
 *  shows the two apart), and a place stands under another place (a tree: it shows its parents). */
const PICKER_MASTERS: Record<string, EntityRecord[]> = {
  org_unit: [rec('u1', 'org_unit', { code: 'WH-01', name: 'Central warehouse' })],
  org_employee: [
    rec('e1', 'org_employee', { code: 'E-01', full_name: 'Aigerim Sarsenova' }),
    rec('e2', 'org_employee', { code: 'E-02', full_name: 'Marat Kenzhebekov' }),
    rec('e3', 'org_employee', { code: 'E-03', full_name: 'Dana Serikova' }),
  ],
  location_node: [
    rec('l1', 'location_node', { code: 'LOC-1', name: 'Hall A, shelf 1' }),
    rec('l2', 'location_node', { code: 'LOC-2', name: 'Receiving dock', parent_id: 'l1' }),
  ],
  catalog_item: [rec('i1', 'catalog_item', { code: 'IT-9', name: 'Safety helmet' })],
  catalog_uom: [rec('m1', 'catalog_uom', { code: 'UOM1', name: 'pcs' })],
  catalog_lot: [rec('t1', 'catalog_lot', { code: 'LOT-2026-001', item_id: 'i1' })],
}

/** The routes of the count screens; the masters of the entity query are the ones of the screen. */
const routesOf = (masters: Record<string, EntityRecord[]>): FixtureRoute[] => [
  {
    match: (path, method) => path === '/api/v1/entities/query' && method === 'POST',
    reply: (state, _p, body) => {
      const b = (body ?? {}) as { entity_type?: string; filters?: { field: string; value?: unknown }[] }
      const ids = b.filters?.find((f) => f.field === 'record_id')?.value
      let items = state === 'empty' ? [] : (masters[b.entity_type ?? ''] ?? [])
      if (Array.isArray(ids)) items = items.filter((r) => ids.includes(r.record_id))
      return { status: 200, body: { items, next_cursor: null } }
    },
  },
  {
    match: (path, method) => /\/counts$/.test(path) && method === 'GET',
    reply: (state) => ({ status: 200, body: { rows: state === 'empty' ? [] : ORDERS, next_cursor: null } }),
  },
  {
    match: (path, method) => /\/counts\/c\d$/.test(path) && method === 'GET',
    reply: (_s, path) => ({ status: 200, body: ORDERS.find((o) => path.endsWith(o.id)) ?? ORDERS[0] }),
  },
  {
    match: (path, method) => /\/counts\/c\d\/lines$/.test(path) && method === 'GET',
    reply: (state) => ({ status: 200, body: { rows: state === 'empty' ? [] : LINES, next_cursor: null } }),
  },
  {
    match: (path, method) => /\/counts\/c\d\/entries$/.test(path) && method === 'GET',
    reply: (state) => ({ status: 200, body: { rows: state === 'empty' ? [] : ENTRIES, next_cursor: null } }),
  },
]

export const routes: FixtureRoute[] = routesOf(MASTERS)
/** The routes of the screens that show a picker of the shared search-and-choose field (REQ-968). */
export const pickerRoutes: FixtureRoute[] = routesOf(PICKER_MASTERS)

const AUTH = {
  session: { token: 'harness', tenant_id: 'harness-tenant' } as unknown as UserSession,
  isAuthenticated: true,
} as unknown as AuthContextValue

function withAuth(page: ReactElement): ReactElement {
  return (
    <AuthContext.Provider value={AUTH}>
      <AccessStateProvider
        state={{ status: 'ready', info: { roles: [], platform_tenant: false, permissions: ['StockRead', 'StockCountOrder', 'StockCountRecord'] } }}
      >
        <>
          {page}
        </>
      </AccessStateProvider>
    </AuthContext.Provider>
  )
}

/** The order form after a failed save: clicks Save once the pickers have loaded, so the error state is on screen. */
function FormAfterFailedSave({ order }: { order?: CountOrder }) {
  useEffect(() => {
    document.querySelector<HTMLButtonElement>('[data-testid="count-save"]')?.click()
  }, [])
  return (
    <StockIntlProvider>
      <div className="lf-card">
        <CountOrderForm order={order} onSaved={() => undefined} onDiscard={() => undefined} />
      </div>
    </StockIntlProvider>
  )
}
const PARTIAL = { ...ORDERS[0], chair_employee_id: '', location_ids: [], planned_end: '2026-11-09T12:00:00Z' } as unknown as CountOrder

/** REQ-968: opens a picker of the count screens the way a person does, by its focus; a `term` is
 *  typed into it, so the capture shows the list of the records or the state of "nothing found". */
function OpenPicker({ name, term }: { name: string; term?: string }) {
  useEffect(() => {
    let frame = 0
    let tries = 0
    const tick = () => {
      const input = document.querySelector<HTMLInputElement>(`[data-testid="count-field-${name}-input"]`)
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

/** REQ-968: opens the form of a new count order (the button of the page header). */
function OpenNew() {
  useEffect(() => {
    let frame = 0
    let tries = 0
    const tick = () => {
      const button = document.querySelector<HTMLButtonElement>('[data-testid="count-new"]')
      if (button) {
        button.click()
        return
      }
      if (tries++ < 600) frame = requestAnimationFrame(tick)
    }
    frame = requestAnimationFrame(tick)
    return () => cancelAnimationFrame(frame)
  }, [])
  return null
}

/** REQ-968: opens the surplus form of the count sheet (the button of the section). */
function OpenSurplus() {
  useEffect(() => {
    let frame = 0
    let tries = 0
    const tick = () => {
      const button = document.querySelector<HTMLButtonElement>('[data-testid="surplus-show"]')
      if (button) {
        button.click()
        return
      }
      if (tries++ < 600) frame = requestAnimationFrame(tick)
    }
    frame = requestAnimationFrame(tick)
    return () => cancelAnimationFrame(frame)
  }, [])
  return null
}

export const stockCountScreens: HarnessScreen[] = [
  { name: 'stock-counts', initialPath: '/admin/stock/counts/c1', routePattern: '/admin/stock/counts/:id', routes, render: () => withAuth(<CountsPage />) },
  { name: 'stock-count-notfound', initialPath: '/admin/stock/counts/c9', routePattern: '/admin/stock/counts/:id', routes: [{ match: (path, method) => /\/counts\/c9$/.test(path) && method === 'GET', reply: () => ({ status: 404, body: { type: 'about:blank', title: 'x', status: 404 } }) }, ...routes], render: () => withAuth(<CountsPage />) },
  { name: 'stock-count-sheet', initialPath: '/admin/stock/counts/c2', routePattern: '/admin/stock/counts/:id', routes, render: () => withAuth(<CountsPage />) },
  { name: 'stock-count-form-errors', routes, render: () => withAuth(<FormAfterFailedSave />) },
  { name: 'stock-count-form-partial', routes, render: () => withAuth(<FormAfterFailedSave order={PARTIAL} />) },
  // REQ-968: the pickers of the count screens with their list open (the shared search-and-choose field).
  {
    name: 'stock-count-order-form-picker',
    initialPath: '/admin/stock/counts',
    routePattern: '/admin/stock/counts',
    routes: pickerRoutes,
    render: () => withAuth(<><CountsPage /><OpenNew /><OpenPicker name="org-unit" /></>),
  },
  {
    name: 'stock-count-sheet-picker',
    initialPath: '/admin/stock/counts/c2',
    routePattern: '/admin/stock/counts/:id',
    routes: pickerRoutes,
    render: () => withAuth(<><CountsPage /><OpenSurplus /><OpenPicker name="place" /></>),
  },
  {
    name: 'stock-count-scan-field-picker',
    initialPath: '/admin/stock/counts/c2',
    routePattern: '/admin/stock/counts/:id',
    routes: pickerRoutes,
    render: () => withAuth(<><CountsPage /><OpenPicker name="current-place" /></>),
  },
]
