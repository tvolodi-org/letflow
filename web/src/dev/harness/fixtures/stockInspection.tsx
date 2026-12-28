/** Harness fixtures of the form of the inspection of an issued receipt (REQ-949, BP-STOCK-46). Invented data
 *  only: the receipts of the picker, the receipt with its lines and the inspection that was saved.
 *
 *  The screens are the states of the form: the picker with a receipt chosen (the rows of the receipt), the
 *  first use of the form (no receipt chosen yet), a receipt without lines (nothing to inspect), the empty list
 *  of receipts, the loading and the load error of the picker, the refusal of a user without the atom
 *  StockInspect, the New menu of the documents list (the entry point of the inspection) and the read-only view
 *  of a saved inspection. Three more are the arrangement of the tabs (the header pane and the lines pane), the
 *  refusal of the server on a save (the banner of the form) and the invalid form (the error of every field
 *  that carries one). */
import { useEffect, useRef, type ReactElement } from 'react'
import { AuthContext, type AuthContextValue } from '@/auth/AuthContext'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import type { AccessState } from '@/auth/access/types'
import DocumentNewPage from '@/modules/stock/documents/DocumentNewPage'
import DocumentPage from '@/modules/stock/documents/DocumentPage'
import DocumentsPage from '@/modules/stock/documents/DocumentsPage'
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
  catalog_item: [
    rec('i1', 'catalog_item', { name: 'Laptop 14 inch, aluminium case, 16 GB', base_uom_id: 'm1' }),
    rec('i2', 'catalog_item', { name: 'Safety helmet, white, EN 397', base_uom_id: 'm1' }),
  ],
  catalog_uom: [rec('m1', 'catalog_uom', { name: 'pcs' })],
  // The org unit of the receipts: the list of the stock documents shows it by its name and never by its id
  // (the shared reference label), so the master carries one.
  org_unit: [rec('u1', 'org_unit', { name: 'Warehouse team' })],
  // The lot of the first line: the read-only view of the inspection shows it by its code.
  catalog_lot: [rec('t1', 'catalog_lot', { code: 'LOT-2026-001', item_id: 'i1' })],
}

const RECEIPT_LINES = [
  { line_id: 'ln1', line_no: 1, catalog_item_id: 'i1', catalog_uom_id: 'm1', catalog_lot_id: 't1', quantity: '12.000000000' },
  { line_id: 'ln2', line_no: 2, catalog_item_id: 'i2', catalog_uom_id: 'm1', catalog_lot_id: null, quantity: '250.000000000' },
]
const RECEIPT = {
  id: 'r1', kind: 'receipt', state: 'issued', number: 'RC-000042',
  org_unit_id: 'u1', location_id: 'l1', responsible_id: 'e1', counterparty_id: 'c1',
  event_time: '2026-12-20T09:15:00Z', note: 'Delivery on the morning truck', issued_at: '2026-12-20T10:00:00Z',
  lines: RECEIPT_LINES,
}
const INSPECTION = {
  id: 'ins1', kind: 'inspection', state: 'issued', number: 'INS-000001',
  receipt_document_id: 'r1', receipt_version_no: 2,
  org_unit_id: 'u1', location_id: 'l1', responsible_id: 'e1',
  event_time: '2026-12-21T09:15:00Z', note: 'Two boxes were damaged on the way', issued_at: '2026-12-21T10:00:00Z',
  lines: [
    { line_id: 'yl1', line_no: 1, catalog_item_id: 'i1', catalog_uom_id: 'm1', catalog_lot_id: 't1', received_quantity: '12.000000000', damaged_quantity: '2.000000000' },
    { line_id: 'yl2', line_no: 2, catalog_item_id: 'i2', catalog_uom_id: 'm1', catalog_lot_id: null, received_quantity: '250.000000000', damaged_quantity: '0.000000000' },
  ],
}
/** A receipt without lines: nothing to inspect (the server refuses an inspection of such a receipt). */
const EMPTY_RECEIPT = {
  id: 'r2', kind: 'receipt', state: 'posted', number: 'RC-000041',
  org_unit_id: 'u1', location_id: 'l1', responsible_id: 'e1', counterparty_id: 'c1',
  event_time: '2026-12-19T09:15:00Z', note: null, issued_at: '2026-12-19T10:00:00Z',
  lines: [],
}
/** The rows of the picker: the receipts the server accepts for an inspection, the issued and the posted ones. */
const RECEIPT_ROWS = [
  { id: 'r1', kind: 'receipt', state: 'issued', number: 'RC-000042', org_unit_id: 'u1', event_time: '2026-12-20T09:15:00Z' },
  { id: 'r2', kind: 'receipt', state: 'posted', number: 'RC-000041', org_unit_id: 'u1', event_time: '2026-12-19T09:15:00Z' },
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
    reply: (state) => ({ status: 200, body: { next_cursor: null, rows: state === 'empty' ? [] : RECEIPT_ROWS } }),
  },
  {
    match: (path, method) => path.startsWith('/api/v1/modules/stock/documents/') && method === 'GET',
    reply: (_s, path) => {
      const id = decodeURIComponent(path.split('/').pop() ?? '')
      if (id === 'ins1') return { status: 200, body: INSPECTION }
      if (id === 'r1') return { status: 200, body: RECEIPT }
      if (id === 'r2') return { status: 200, body: EMPTY_RECEIPT }
      return { status: 404, body: { error: 'not_found' } }
    },
  },
]

/** The routes of the picker in its own states: the list of the receipts answers nothing (the empty state of the
 *  picker), never answers (its skeleton) or fails (its load error with the Retry). The other routes are the
 *  shared ones. */
function pickerRoutes(reply: FixtureRoute['reply'], pending = false): FixtureRoute[] {
  const list = routes.filter((r) => !r.match('/api/v1/modules/stock/documents', 'GET'))
  return [
    ...list,
    { match: (path, method) => path === '/api/v1/modules/stock/documents' && method === 'GET', pending, reply },
  ]
}

/** The preferences route of the tabs arrangement: the user chose the tabs layout for the document form
 *  (owner checklist item 21: every panel obeys the layout setting). The screens without this route get the
 *  default arrangement (`row`). */
function preferencesRoutes(layout: 'row' | 'tabs'): FixtureRoute[] {
  return [
    {
      match: (path, method) => path === '/api/v1/me/preferences' && method === 'GET',
      reply: () => ({
        status: 200,
        body: {
          preferences: { 'ui.document_layout': layout },
          effective: { 'ui.document_layout': layout },
          tenant_defaults: { 'ui.document_layout_default': layout },
        },
      }),
    },
  ]
}

/** The save of the inspection is refused: the receipt already has an inspection that is not cancelled. The
 *  refusal of the server is the banner of the form (the design system is silent on a refusal that names no
 *  field, so it goes to the banner of the bar of the document). */
function refusedSaveRoutes(): FixtureRoute[] {
  return [
    {
      match: (path, method) => path === '/api/v1/modules/stock/inspections' && method === 'POST',
      reply: () => ({
        status: 409,
        body: { title: 'Conflict', type: 'about:blank', status: 409, reason: 'receipt_already_inspected' },
      }),
    },
  ]
}

const AUTH = {
  session: { token: 'harness', tenant_id: 'harness-tenant' } as unknown as UserSession,
  isAuthenticated: true,
} as unknown as AuthContextValue
/** A holder of the atom of the inspection: the administrators. */
const WITH_INSPECT: AccessState = {
  status: 'ready',
  info: { roles: [], platform_tenant: false, permissions: ['StockRead', 'StockPost', 'StockInspect'] },
}
/** A user without it: the storekeeper holds StockPost only. */
const WITHOUT_INSPECT: AccessState = {
  status: 'ready',
  info: { roles: [], platform_tenant: false, permissions: ['StockRead', 'StockPost'] },
}

function withAccess(page: ReactElement, access: AccessState): ReactElement {
  return (
    <AuthContext.Provider value={AUTH}>
      <AccessStateProvider state={access}>
        <div className="lf-main">
          <main className="lf-content">{page}</main>
        </div>
      </AccessStateProvider>
    </AuthContext.Provider>
  )
}

/** Harness only: chooses the receipt in the picker of the form, so the shot shows the rows of the receipt. */
async function chooseReceipt(receiptId: string): Promise<void> {
  for (let i = 0; i < 100; i += 1) {
    const holder = document.querySelector<HTMLElement>('[data-testid="inspection-receipt-picker"]')
    const select = holder?.querySelector<HTMLSelectElement>('select')
    if (select) {
      Object.getOwnPropertyDescriptor(HTMLSelectElement.prototype, 'value')?.set?.call(select, receiptId)
      select.dispatchEvent(new Event('change', { bubbles: true }))
      await new Promise((r) => window.setTimeout(r, 500))
      return
    }
    await new Promise((r) => window.setTimeout(r, 50))
  }
}

/** Harness only: the receipt is chosen and the damage of the first line is written (the invalid form is a state
 *  of its own: the damage of the second line is empty). */
function WithReceipt({ children, receiptId = 'r1' }: { children: ReactElement; receiptId?: string }): ReactElement {
  const running = useRef<Promise<void> | null>(null)
  useEffect(() => {
    const release = holdHarnessReady()
    running.current ??= chooseReceipt(receiptId)
    void running.current.finally(() => window.setTimeout(release, 400))
    return release
  }, [receiptId])
  return children
}

/** Harness only: opens the New menu of the documents list, so the shot shows the entry point of the
 *  inspection (the item 'Inspection' of the menu). */
async function openNewMenu(): Promise<void> {
  for (let i = 0; i < 100; i += 1) {
    const trigger = document.querySelector<HTMLElement>('[data-testid="document-new"]')
    if (trigger) {
      trigger.click()
      await new Promise((r) => window.setTimeout(r, 500))
      return
    }
    await new Promise((r) => window.setTimeout(r, 50))
  }
}

/** Harness only: the New menu of the documents list is open. */
function WithOpenMenu({ children }: { children: ReactElement }): ReactElement {
  const running = useRef<Promise<void> | null>(null)
  useEffect(() => {
    const release = holdHarnessReady()
    running.current ??= openNewMenu()
    void running.current.finally(() => window.setTimeout(release, 400))
    return release
  }, [])
  return children
}

/** Harness only: opens the Lines tab of the tabs arrangement, so the shot shows the lines pane of the form
 *  (the tab list itself is in the shot: the arrangement is what the owner checklist item 21 asks for). */
async function openLinesTab(): Promise<void> {
  for (let i = 0; i < 100; i++) {
    const tab = document.querySelector<HTMLElement>('[data-testid="document-tab-lines"]')
    if (tab) {
      tab.click()
      await new Promise((r) => window.setTimeout(r, 500))
      return
    }
    await new Promise((r) => window.setTimeout(r, 50))
  }
}

/** Harness only: the Lines tab of the tabs arrangement is open. */
function WithLinesTab({ children }: { children: ReactElement }): ReactElement {
  const running = useRef<Promise<void> | null>(null)
  useEffect(() => {
    const release = holdHarnessReady()
    running.current ??= openLinesTab()
    void running.current.finally(() => window.setTimeout(release, 400))
    return release
  }, [])
  return children
}

/** Harness only: writes a value into a controlled input (React reads the `input` event). */
function writeInput(input: HTMLInputElement, value: string): void {
  const setter = Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value')?.set
  setter?.call(input, value)
  input.dispatchEvent(new Event('input', { bubbles: true }))
}

/** Harness only: writes the damaged quantity of every line of the receipt and saves, so the shot shows the
 *  refusal of the server (the banner of the form). */
async function fillAndSave(): Promise<void> {
  await chooseReceipt('r1')
  for (let i = 0; i < 100; i++) {
    const inputs = [...document.querySelectorAll<HTMLInputElement>('[data-testid^="inspection-damaged-"]')]
    if (inputs.length > 0) {
      inputs.forEach((input, index) => writeInput(input, index === 0 ? '2' : '0'))
      await new Promise((r) => window.setTimeout(r, 300))
      const save = document.querySelector<HTMLElement>('[data-testid="inspection-save"]')
      save?.click()
      await new Promise((r) => window.setTimeout(r, 600))
      return
    }
    await new Promise((r) => window.setTimeout(r, 50))
  }
}

/** Harness only: the form is filled and saved, and the server refused it. */
function WithRefusedSave({ children }: { children: ReactElement }): ReactElement {
  const running = useRef<Promise<void> | null>(null)
  useEffect(() => {
    const release = holdHarnessReady()
    running.current ??= fillAndSave()
    void running.current.finally(() => window.setTimeout(release, 400))
    return release
  }, [])
  return children
}

/** Harness only: writes a damaged quantity above the received one and leaves the second line empty, then
 *  presses Save. The form refuses before the call, so the shot shows the error of every field that carries
 *  one (the damage above the received quantity and the empty damage). */
async function fillInvalidAndSave(): Promise<void> {
  await chooseReceipt('r1')
  for (let i = 0; i < 100; i++) {
    const inputs = [...document.querySelectorAll<HTMLInputElement>('[data-testid^="inspection-damaged-"]')]
    if (inputs.length > 0) {
      // The received quantity of the first line of the receipt is 12: a damage of 999 is above it.
      inputs.forEach((input, index) => writeInput(input, index === 0 ? '999' : ''))
      await new Promise((r) => window.setTimeout(r, 300))
      const save = document.querySelector<HTMLElement>('[data-testid="inspection-save"]')
      save?.click()
      await new Promise((r) => window.setTimeout(r, 600))
      return
    }
    await new Promise((r) => window.setTimeout(r, 50))
  }
}

/** Harness only: the form is invalid and shows the error of every field that carries one. */
function WithInvalidSave({ children }: { children: ReactElement }): ReactElement {
  const running = useRef<Promise<void> | null>(null)
  useEffect(() => {
    const release = holdHarnessReady()
    running.current ??= fillInvalidAndSave()
    void running.current.finally(() => window.setTimeout(release, 400))
    return release
  }, [])
  return children
}

export const stockInspectionScreens: HarnessScreen[] = [
  // The states of the form: the picker with a receipt chosen (the rows of the receipt), the first use of the
  // form (no receipt chosen yet), a receipt without lines (nothing to inspect), the empty list of the receipts,
  // the loading and the load error of the picker.
  { name: 'stock-inspection-form', routes, initialPath: '/?kind=inspection', render: () => withAccess(<WithReceipt><DocumentNewPage /></WithReceipt>, WITH_INSPECT) },
  { name: 'stock-inspection-form-firstuse', routes, initialPath: '/?kind=inspection', render: () => withAccess(<DocumentNewPage />, WITH_INSPECT) },
  { name: 'stock-inspection-form-nolines', routes, initialPath: '/?kind=inspection', render: () => withAccess(<WithReceipt receiptId="r2"><DocumentNewPage /></WithReceipt>, WITH_INSPECT) },
  { name: 'stock-inspection-picker-empty', routes: pickerRoutes(() => ({ status: 200, body: { next_cursor: null, rows: [] } })), initialPath: '/?kind=inspection', render: () => withAccess(<DocumentNewPage />, WITH_INSPECT) },
  { name: 'stock-inspection-picker-loading', routes: pickerRoutes(() => ({ status: 200, body: { next_cursor: null, rows: RECEIPT_ROWS } }), true), initialPath: '/?kind=inspection', render: () => withAccess(<DocumentNewPage />, WITH_INSPECT) },
  { name: 'stock-inspection-picker-error', routes: pickerRoutes(() => ({ status: 500, body: { type: 'about:blank', title: 'Fixture error', status: 500 } })), initialPath: '/?kind=inspection', render: () => withAccess(<DocumentNewPage />, WITH_INSPECT) },
  { name: 'stock-inspection-form-refused', routes, initialPath: '/?kind=inspection', render: () => withAccess(<DocumentNewPage />, WITHOUT_INSPECT) },
  // The form in the tabs arrangement (the layout setting of the user): the header pane, the lines pane and the
  // refusal of the server (the banner of the form).
  { name: 'stock-inspection-form-tabs', routes: [...routes, ...preferencesRoutes('tabs')], initialPath: '/?kind=inspection', render: () => withAccess(<WithReceipt><DocumentNewPage /></WithReceipt>, WITH_INSPECT) },
  { name: 'stock-inspection-form-tabs-lines', routes: [...routes, ...preferencesRoutes('tabs')], initialPath: '/?kind=inspection', render: () => withAccess(<WithReceipt><WithLinesTab><DocumentNewPage /></WithLinesTab></WithReceipt>, WITH_INSPECT) },
  { name: 'stock-inspection-form-refused-save', routes: [...routes, ...refusedSaveRoutes()], initialPath: '/?kind=inspection', render: () => withAccess(<WithRefusedSave><DocumentNewPage /></WithRefusedSave>, WITH_INSPECT) },
  // The invalid form: the error of every field that carries one (the damage above the received quantity and
  // the empty damage of the second line). The form refuses before the call, so the shot shows no banner.
  { name: 'stock-inspection-form-invalid', routes, initialPath: '/?kind=inspection', render: () => withAccess(<WithInvalidSave><DocumentNewPage /></WithInvalidSave>, WITH_INSPECT) },
  // The entry point of the inspection: the New menu of the documents list, opened.
  { name: 'stock-inspection-new-menu', routes, initialPath: '/', render: () => withAccess(<WithOpenMenu><DocumentsPage /></WithOpenMenu>, WITH_INSPECT) },
  { name: 'stock-inspection-view', routes, initialPath: '/ins1', routePattern: '/:id', render: () => withAccess(<DocumentPage />, WITH_INSPECT) },
]
