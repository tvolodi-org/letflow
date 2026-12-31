/** Harness fixtures of the shared search-and-choose picker of the balances screen (REQ-968, slice 2):
 *  the four filters of the balances screen that hold a record, with the list of one of them open.
 *  Invented data only. */
import { useEffect, type ReactElement } from 'react'
import { AuthContext, type AuthContextValue } from '@/auth/AuthContext'
import BalancesPage from '@/modules/stock/register/BalancesPage'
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

/** The masters of the family with a code and a name each (the shared picker shows the two apart); a place
 *  stands under another place (a tree: it shows its parents on a second line). */
const MASTERS: Record<string, EntityRecord[]> = {
  catalog_item: [
    rec('i1', 'catalog_item', { code: 'ITM-0001', name: 'Laptop 14 inch, aluminium case, 16 GB' }),
    rec('i2', 'catalog_item', { code: 'ITM-0002', name: 'Safety helmet' }),
  ],
  location_node: [
    rec('l1', 'location_node', { code: 'WH-ALA', name: 'Almaty central warehouse' }),
    rec('l2', 'location_node', { code: 'DOCK-1', name: 'Receiving dock', parent_id: 'l1' }),
  ],
  org_unit: [rec('u1', 'org_unit', { code: 'WT', name: 'Warehouse team' })],
  org_employee: [
    rec('e1', 'org_employee', { code: 'E-017', full_name: 'Aigerim Sarsenova' }),
    rec('e2', 'org_employee', { code: 'E-018', full_name: 'Marat Kenzhebekov' }),
  ],
  catalog_lot: [rec('t1', 'catalog_lot', { code: 'LOT-2026-001', item_id: 'i1' })],
  catalog_uom: [rec('m1', 'catalog_uom', { code: 'PCS', name: 'pcs' })],
}

const BALANCES = [
  { sku: 'i1', location: 'l1', org_unit: 'u1', responsible: 'e1', lot: 't1', unit_ref: 'm1', quantity: '12.000' },
  { sku: 'i2', location: 'l2', org_unit: 'u1', responsible: null, lot: null, unit_ref: 'm1', quantity: '0.000' },
]

const routes: FixtureRoute[] = [
  {
    match: (path, method) => path === '/api/v1/entities/query' && method === 'POST',
    reply: (state, _p, body) => {
      const b = (body ?? {}) as { entity_type?: string; filters?: { field: string; value?: unknown }[] }
      const ids = b.filters?.find((f) => f.field === 'record_id')?.value
      let items = state === 'empty' ? [] : (MASTERS[b.entity_type ?? ''] ?? [])
      if (Array.isArray(ids)) items = items.filter((r) => ids.includes(r.record_id))
      return { status: 200, body: { items, next_cursor: null } }
    },
  },
  {
    match: (path, method) => path === '/api/v1/modules/stock/balances' && method === 'GET',
    reply: (state) => ({ status: 200, body: { ledger_seq: 1042, next_cursor: null, rows: state === 'empty' ? [] : BALANCES } }),
  },
]

const AUTH = {
  session: { token: 'harness', tenant_id: 'harness-tenant' } as unknown as UserSession,
  isAuthenticated: true,
} as unknown as AuthContextValue

function withAuth(page: ReactElement): ReactElement {
  return (
    <AuthContext.Provider value={AUTH}>
      <>{page}</>
    </AuthContext.Provider>
  )
}

/** REQ-968: opens the list of a filter the way a person does, by its focus (the screenshot tool cannot
 *  click). The list of the item filter shows the code of the record first and its name after it.
 *
 *  On a phone the filters of the screen stand behind the button "Filters" (T-5428): the sheet opens
 *  first, and the picker of the filter then stands INSIDE the sheet (a dialog). The picture of the
 *  phone therefore shows the list of the picker inside the sheet, the way the person meets it. */
function OpenPicker({ name }: { name: string }) {
  useEffect(() => {
    let frame = 0
    let tries = 0
    let sheetAsked = false
    const tick = () => {
      // The button of the filters exists only on a phone; on a desktop the filters stand in the bar.
      const filtersButton = document.querySelector<HTMLElement>('[data-testid="filter-bar-filters"]')
      if (filtersButton && !sheetAsked) {
        sheetAsked = true
        filtersButton.click()
        frame = requestAnimationFrame(tick)
        return
      }
      const input = document.querySelector<HTMLInputElement>(`[data-testid="balance-filter-${name}-input"]`)
      if (input && !input.disabled) {
        input.focus()
        input.click()
        return
      }
      if (tries++ < 600) frame = requestAnimationFrame(tick)
    }
    frame = requestAnimationFrame(tick)
    return () => cancelAnimationFrame(frame)
  }, [name])
  return null
}

export const stockBalancesPickerScreens: HarnessScreen[] = [
  {
    name: 'stock-balances-picker',
    routes,
    render: () => withAuth(<><BalancesPage /><OpenPicker name="item" /></>),
  },
  {
    // The same screen without the automatic opening: the browser test opens the sheet of the filters
    // and the list of the picker with the mouse itself (the rule of the design page for a picker in
    // a dialog: the list lies above the dialog and its shade, and a record is chosen there with the
    // mouse).
    name: 'stock-balances-picker-phone',
    routes,
    render: () => withAuth(<BalancesPage />),
  },
]
