/** Harness fixtures of the stock inspection screens (task T-3454, owner D-222 option B). Invented data only. */
import { useEffect, useRef, type ReactElement } from 'react'
import { AuthContext, type AuthContextValue } from '@/auth/AuthContext'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import DocumentNewPage from '@/modules/stock/documents/DocumentNewPage'
import DocumentPage from '@/modules/stock/documents/DocumentPage'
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
  catalog_item: [
    rec('i1', 'catalog_item', { name: 'Aluminium profile 20x20, 6 m', base_uom_id: 'm1' }),
    rec('i2', 'catalog_item', { name: 'Sealing tape, 50 mm', base_uom_id: 'm1' }),
  ],
  catalog_counterparty: [rec('c1', 'catalog_counterparty', { name: 'Steppe Supply LLP' })],
  location_node: [rec('l1', 'location_node', { name: 'Almaty central warehouse' })],
  org_unit: [rec('u1', 'org_unit', { name: 'Warehouse team' })],
  org_employee: [rec('e1', 'org_employee', { full_name: 'Aigerim Sarsenova' })],
  catalog_lot: [rec('t1', 'catalog_lot', { code: 'LOT-2026-014', item_id: 'i1' })],
  catalog_uom: [rec('m1', 'catalog_uom', { name: 'pcs' })],
}

/** The issued receipt the inspection names. */
const RECEIPT = {
  id: 'r1', kind: 'receipt', state: 'issued', number: 'RCP-000042', issued_at: '2026-11-04T09:15:00Z',
  org_unit_id: 'u1', location_id: 'l1', responsible_id: 'e1', event_time: '2026-11-04T09:15:00Z',
  note: 'Delivery on the morning truck',
  lines: [
    { line_id: 'x1', line_no: 1, catalog_item_id: 'i1', catalog_uom_id: 'm1', catalog_lot_id: 't1', quantity: '120.000000000' },
    { line_id: 'x2', line_no: 2, catalog_item_id: 'i2', catalog_uom_id: 'm1', catalog_lot_id: null, quantity: '40.000000000' },
  ],
}

/** The inspection of that receipt, saved and issued. */
const INSPECTION = {
  id: 'ins1', kind: 'inspection', state: 'issued', number: 'INS-000007', issued_at: '2026-11-05T08:20:00Z',
  org_unit_id: 'u1', location_id: null, responsible_id: null, event_time: null,
  note: 'Two boxes arrived wet',
  receipt_document_id: 'r1', receipt_version_no: 2,
  lines: [
    { line_id: 'y1', line_no: 1, catalog_item_id: 'i1', catalog_uom_id: 'm1', catalog_lot_id: 't1', received_quantity: '120.000000000', damaged_quantity: '6.000000000' },
    { line_id: 'y2', line_no: 2, catalog_item_id: 'i2', catalog_uom_id: 'm1', catalog_lot_id: null, received_quantity: '40.000000000', damaged_quantity: '0.000000000' },
  ],
}

const ROWS = [
  { id: 'r1', kind: 'receipt', state: 'issued', number: 'RCP-000042', org_unit_id: 'u1', event_time: '2026-11-04T09:15:00Z' },
  { id: 'ins1', kind: 'inspection', state: 'issued', number: 'INS-000007', org_unit_id: 'u1', event_time: null },
]

export const routes: FixtureRoute[] = [
  {
    match: (path, method) => path === '/api/v1/entities/query' && method === 'POST',
    reply: (state, _p, body) => {
      const b = (body ?? {}) as { entity_type?: string; filters?: { field: string; op: string; value?: unknown }[] }
      const ids = b.filters?.find((f) => f.field === 'record_id')?.value
      let items = state === 'empty' ? [] : (MASTERS[b.entity_type ?? ''] ?? [])
      if (Array.isArray(ids)) items = items.filter((r) => ids.includes(r.record_id))
      return { status: 200, body: { items, next_cursor: null } }
    },
  },
  {
    match: (path, method) => path === '/api/v1/modules/stock/documents' && method === 'GET',
    reply: (state) => ({ status: 200, body: { next_cursor: null, rows: state === 'empty' ? [] : ROWS } }),
  },
  {
    match: (path, method) => path.startsWith('/api/v1/modules/stock/documents/') && method === 'GET',
    reply: (_s, path) => {
      const id = decodeURIComponent(path.split('/').pop() ?? '')
      const doc = id === 'ins1' ? INSPECTION : id === 'r1' ? RECEIPT : null
      return doc ? { status: 200, body: doc } : { status: 404, body: { error: 'not_found' } }
    },
  },
]

export const AUTH = {
  session: { token: 'harness', tenant_id: 'harness-tenant' } as unknown as UserSession,
  isAuthenticated: true,
} as unknown as AuthContextValue
export const ACCESS = {
  status: 'ready' as const,
  info: { roles: [], platform_tenant: false, permissions: ['StockRead', 'StockPost', 'StockReverse'] },
}

export function withAuth(page: ReactElement): ReactElement {
  return (
    <AuthContext.Provider value={AUTH}>
      <AccessStateProvider state={ACCESS}>
        <div className="lf-main">
          <main className="lf-content">{page}</main>
        </div>
      </AccessStateProvider>
    </AuthContext.Provider>
  )
}

/** Harness only: chooses the receipt of the inspection form and writes the damaged quantities (a screenshot
 *  cannot click the picker). The native value setter is used so React sees the change. `submit` presses Save,
 *  so the client check shows its error. */
export function FillInspection({
  children,
  damaged = { 'inspection-damaged-1': '6', 'inspection-damaged-2': '0' },
  submit = false,
}: {
  children: ReactElement
  damaged?: Record<string, string>
  submit?: boolean
}): ReactElement {
  const filled = useRef(false)
  useEffect(() => {
    const timer = window.setInterval(() => {
      const select = document.querySelector<HTMLSelectElement>('[data-testid="inspection-receipt"] select')
      const option = select ? Array.from(select.options).find((o) => o.value === 'r1') : undefined
      if (select && option && select.value !== 'r1') {
        const setter = Object.getOwnPropertyDescriptor(HTMLSelectElement.prototype, 'value')?.set
        setter?.call(select, 'r1')
        select.dispatchEvent(new Event('change', { bubbles: true }))
      }
      const inputs = Array.from(document.querySelectorAll<HTMLInputElement>('[data-testid^="inspection-damaged-"]'))
      for (const input of inputs) {
        const value = damaged[input.dataset['testid'] ?? '']
        if (value === undefined || input.value === value) continue
        const setter = Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value')?.set
        setter?.call(input, value)
        input.dispatchEvent(new Event('input', { bubbles: true }))
      }
      // The receipt is chosen and every line of it carries a damaged quantity.
      if (!(select && select.value === 'r1' && inputs.length === Object.keys(damaged).length)) return
      if (!filled.current) {
        // One tick later React has the values in its state.
        filled.current = true
        return
      }
      if (submit) {
        document.querySelector<HTMLButtonElement>('[data-testid="inspection-save"]')?.click()
      }
      window.clearInterval(timer)
    }, 40)
    return () => window.clearInterval(timer)
  }, [damaged, submit])
  return children
}

export const stockInspectionScreens: HarnessScreen[] = [
  { name: 'stock-inspection-new', routes, initialPath: '/?kind=inspection', render: () => withAuth(<DocumentNewPage />) },
  {
    name: 'stock-inspection-form',
    routes,
    initialPath: '/?kind=inspection',
    render: () => withAuth(<FillInspection><DocumentNewPage /></FillInspection>),
  },
  {
    name: 'stock-inspection-validation',
    routes,
    initialPath: '/?kind=inspection',
    render: () => withAuth(
      <FillInspection damaged={{ 'inspection-damaged-1': '999', 'inspection-damaged-2': '0' }} submit>
        <DocumentNewPage />
      </FillInspection>,
    ),
  },
  { name: 'stock-inspection-view', routes, initialPath: '/ins1', routePattern: '/:id', render: () => withAuth(<DocumentPage />) },
]
