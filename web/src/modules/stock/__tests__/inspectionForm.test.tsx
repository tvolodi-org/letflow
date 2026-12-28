// @vitest-environment jsdom
/** REQ-949 (BP-STOCK-46): the form of the inspection of an issued receipt. The route of the form and the gate of
 *  the create menu on the atom StockInspect, the picker of the receipt and its empty state, the rows of the lines
 *  and the exact comparison of the damaged quantity with the received one, the bounds in bytes, the one call with
 *  its body, the errors of an invalid form (and no call), the refusals of the server in words and the landing on
 *  the read-only view of the document that was saved. */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, screen, waitFor, within } from '@testing-library/react'
import { useUiLocaleStore } from '@/i18n/uiLocaleStore'
import { stockMessages } from '../stockMessages'
import {
  DOCS,
  LIST,
  MASTERS,
  fakeMasters,
  renderStock,
  stockDoc,
  withInspect,
  withPost,
  withPostAndInspect,
} from './stockTestKit'

expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid-stock' }, isAuthenticated: true }),
}))
const clientMock = vi.hoisted(() => ({ post: vi.fn(), patch: vi.fn(), get: vi.fn(), put: vi.fn(), delete: vi.fn() }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))

const INSPECTIONS = '/api/v1/modules/stock/inspections'
const FORM = `${LIST}/new?kind=inspection`

/** The receipt the picker offers: two lines, the quantities the inspector writes the damage of. */
const RECEIPT = {
  ...stockDoc({
    id: 'r1', kind: 'receipt', state: 'issued', number: 'RCP-000042',
    lines: [
      { line_id: 'x1', line_no: 1, catalog_item_id: 'i1', catalog_uom_id: 'm1', catalog_lot_id: 't1', quantity: '3.000000000' },
      { line_id: 'x2', line_no: 2, catalog_item_id: 'i2', catalog_uom_id: 'm1', catalog_lot_id: null, quantity: '5.000000000' },
    ],
  }),
}
/** The inspection the server answers with: it names the receipt and its issued version. */
const INSPECTION = {
  ...stockDoc({
    id: 'ins1', kind: 'inspection', state: 'issued', number: 'INS-000001',
    receipt_document_id: 'r1', receipt_version_no: 2,
    lines: [
      { line_id: 'y1', line_no: 1, catalog_item_id: 'i1', catalog_uom_id: 'm1', received_quantity: '3.000000000', damaged_quantity: '1.000000000' },
    ],
  }),
}
const ISSUED_ROW = { id: 'r1', kind: 'receipt', state: 'issued', number: 'RCP-000042', org_unit_id: 'u1', event_time: '2026-12-20T09:00:00Z' }
const POSTED_ROW = { id: 'r2', kind: 'receipt', state: 'posted', number: 'RCP-000041', org_unit_id: 'u1', event_time: '2026-12-19T09:00:00Z' }
/** A receipt without lines: there is nothing to inspect (the server refuses such an inspection). */
const RECEIPT_WITHOUT_LINES = {
  ...stockDoc({ id: 'r2', kind: 'receipt', state: 'posted', number: 'RCP-000041', lines: [] }),
}

type Clause = { field: string; op: string; value?: unknown }

/** The server of the form: the list of the receipts (the issued and the posted ones), the receipt itself, the
 *  names of the masters and the one call of the save. `overlap`: both answers of the list carry the same
 *  receipt (the client joins them). `layout`: the arrangement of the document form the user chose (the tabs
 *  arrangement hides the pane that is not open, so the tab list has to be there). */
function fakeServer(opts: { receipts?: boolean; save?: () => Promise<unknown>; overlap?: boolean; layout?: 'row' | 'tabs' } = {}) {
  clientMock.get.mockImplementation(async (path: string, params?: Record<string, string>) => {
    if (path === '/api/v1/me/preferences') {
      return {
        preferences: {},
        effective: { 'ui.document_layout': opts.layout ?? 'row' },
        tenant_defaults: { 'ui.document_layout_default': opts.layout ?? 'row' },
      }
    }
    if (path === DOCS) {
      if (opts.receipts === false) return { next_cursor: null, rows: [] }
      const state = params?.['state']
      if (opts.overlap) return { next_cursor: null, rows: [ISSUED_ROW] }
      return { next_cursor: null, rows: state === 'issued' ? [ISSUED_ROW] : state === 'posted' ? [POSTED_ROW] : [] }
    }
    if (path === `${DOCS}/r1`) return RECEIPT
    if (path === `${DOCS}/r2`) return RECEIPT_WITHOUT_LINES
    if (path === `${DOCS}/ins1`) return INSPECTION
    return { rows: [], next_cursor: null }
  })
  clientMock.post.mockImplementation(async (path: string, body: Record<string, unknown>) => {
    if (path === '/api/v1/entities/query') {
      const filters = (body['filters'] ?? []) as Clause[]
      const ids = filters.find((f) => f.field === 'record_id' && f.op === 'in')?.value as string[] | undefined
      const items = (MASTERS[body['entity_type'] as string] ?? []).filter((r) => !ids || ids.includes(r.record_id))
      return { items, next_cursor: null }
    }
    if (path === INSPECTIONS) {
      if (opts.save) return opts.save()
      return INSPECTION
    }
    return {}
  })
}

const inspectionCalls = () => clientMock.post.mock.calls.filter(([p]) => p === INSPECTIONS)

beforeEach(() => {
  for (const m of Object.values(clientMock)) m.mockReset()
  fakeMasters(clientMock)
  window.localStorage.clear()
  useUiLocaleStore.getState().setLocaleTransient('en')
})
afterEach(() => {
  cleanup()
  window.localStorage.clear()
  useUiLocaleStore.getState().reloadFromEnvironment()
})

/** The picker of the receipt. */
async function pickReceipt(): Promise<void> {
  const picker = await screen.findByLabelText(stockMessages.en['stock.doc.inspection.receipt'])
  fireEvent.change(picker, { target: { value: 'r1' } })
  await screen.findByTestId('inspection-line-1')
}

describe('REQ-949 the route of the form and the gate on the atom StockInspect', () => {
  it('the kind inspection of the create route opens its own form, not the standard one', async () => {
    fakeServer()
    renderStock(FORM, withInspect)
    expect(await screen.findByTestId('inspection-form')).toBeInTheDocument()
    expect(screen.queryByTestId('document-form')).not.toBeInTheDocument()
  })

  it('the create menu offers the inspection to a holder of StockInspect and to nobody else', async () => {
    fakeServer()
    renderStock(LIST, withPostAndInspect)
    fireEvent.click(await screen.findByTestId('document-new'))
    expect(await screen.findByTestId('document-new-inspection')).toBeInTheDocument()

    cleanup()
    fakeServer()
    renderStock(LIST, withPost)
    fireEvent.click(await screen.findByTestId('document-new'))
    await screen.findByTestId('document-new-menu')
    // A holder of StockPost only (the storekeeper) does not see the inspection, and the other items keep their gate.
    expect(screen.queryByTestId('document-new-inspection')).not.toBeInTheDocument()
    expect(screen.getByTestId('document-new-receipt')).toBeInTheDocument()
  })

  it('a user without StockInspect who opens the route directly is refused, not given the form', async () => {
    fakeServer()
    renderStock(FORM, withPost)
    expect(await screen.findByTestId('permission-denied')).toBeInTheDocument()
    expect(screen.queryByTestId('inspection-form')).not.toBeInTheDocument()
  })
})

describe('REQ-949 the picker of the receipt', () => {
  it('offers the issued and the posted receipts by their number, never by an id', async () => {
    fakeServer()
    renderStock(FORM, withInspect)
    const picker = await screen.findByLabelText(stockMessages.en['stock.doc.inspection.receipt'])
    const labels = within(picker).getAllByRole('option').map((o) => o.textContent)
    expect(labels).toContain('RCP-000042')
    expect(labels).toContain('RCP-000041')
    expect(labels.join(' ')).not.toContain('r1')
  })

  it('a receipt that both answers of the list carry is offered once', async () => {
    fakeServer({ overlap: true })
    renderStock(FORM, withInspect)
    const picker = await screen.findByLabelText(stockMessages.en['stock.doc.inspection.receipt'])
    const labels = within(picker).getAllByRole('option').map((o) => o.textContent)
    expect(labels.filter((l) => l === 'RCP-000042')).toHaveLength(1)
  })

  it('an empty list says what is missing and links to the stock documents list', async () => {
    fakeServer({ receipts: false })
    renderStock(FORM, withInspect)
    const empty = await screen.findByTestId('select-empty-state')
    expect(empty).toHaveTextContent(stockMessages.en['stock.doc.inspection.receiptEmpty'])
    expect(within(empty).getByRole('link')).toHaveAttribute('href', LIST)
  })
})

describe('REQ-949 the empty states of the form', () => {
  it('the first use of the form says what is missing and blocks the Save', async () => {
    fakeServer()
    renderStock(FORM, withInspect)
    // No receipt is chosen yet: the card of the lines says what to do, and the Save says why it is blocked.
    const empty = await screen.findByTestId('inspection-lines-empty')
    expect(empty).toHaveTextContent(stockMessages.en['stock.doc.inspection.pickReceipt'])
    expect(screen.getByTestId('inspection-save')).toBeDisabled()
    expect(inspectionCalls()).toHaveLength(0)
  })

  it('a receipt without lines says that there is nothing to inspect and blocks the Save', async () => {
    fakeServer()
    renderStock(FORM, withInspect)
    const picker = await screen.findByLabelText(stockMessages.en['stock.doc.inspection.receipt'])
    fireEvent.change(picker, { target: { value: 'r2' } })
    const empty = await screen.findByTestId('inspection-lines-empty')
    expect(empty).toHaveTextContent(stockMessages.en['stock.doc.inspection.noLines'])
    expect(screen.getByTestId('inspection-save')).toBeDisabled()
    expect(inspectionCalls()).toHaveLength(0)
  })

  it('the Save is blocked while the receipt is read', async () => {
    fakeServer()
    renderStock(FORM, withInspect)
    const picker = await screen.findByLabelText(stockMessages.en['stock.doc.inspection.receipt'])
    fireEvent.change(picker, { target: { value: 'r1' } })
    // The lines of the receipt are not known yet: the Save waits for the read.
    expect(screen.getByTestId('inspection-save')).toBeDisabled()
    await screen.findByTestId('inspection-line-1')
    expect(screen.getByTestId('inspection-save')).not.toBeDisabled()
  })
})

describe('REQ-949 the lines of the receipt', () => {
  it('shows one row per line of the receipt with the item name and the received quantity', async () => {
    fakeServer()
    renderStock(FORM, withInspect)
    await pickReceipt()
    const row = screen.getByTestId('inspection-line-1')
    expect(within(row).getByText('1')).toBeInTheDocument()
    // The item is a readable value, never its id.
    expect(within(row).getByText('Bolt M8')).toBeInTheDocument()
    expect(within(row).getByText('3')).toBeInTheDocument()
    expect(screen.getByTestId('inspection-line-2')).toBeInTheDocument()
  })

  it('a damaged quantity above the received one is refused before the call', async () => {
    fakeServer()
    renderStock(FORM, withInspect)
    await pickReceipt()
    fireEvent.change(screen.getByTestId('inspection-damaged-1'), { target: { value: '4' } })
    fireEvent.click(screen.getByRole('button', { name: stockMessages.en['stock.doc.inspection.save'] }))
    await waitFor(() =>
      expect(screen.getByTestId('inspection-line-1')).toHaveTextContent(
        stockMessages.en['stock.doc.error.damaged_exceeds_received'],
      ),
    )
    expect(inspectionCalls()).toHaveLength(0)
  })

  it('the comparison is exact: a damaged quantity of 3 is not above a received quantity of 3', async () => {
    fakeServer()
    renderStock(FORM, withInspect)
    await pickReceipt()
    fireEvent.change(screen.getByTestId('inspection-damaged-1'), { target: { value: '3' } })
    fireEvent.change(screen.getByTestId('inspection-damaged-2'), { target: { value: '0' } })
    fireEvent.click(screen.getByRole('button', { name: stockMessages.en['stock.doc.inspection.save'] }))
    await waitFor(() => expect(inspectionCalls()).toHaveLength(1))
  })
})

describe('REQ-949 the bounds in bytes', () => {
  it('a note above 500 bytes is refused and no call is made', async () => {
    fakeServer()
    renderStock(FORM, withInspect)
    await pickReceipt()
    fireEvent.change(screen.getByTestId('inspection-note'), {
      target: { value: 'n'.repeat(501) },
    })
    fireEvent.click(screen.getByRole('button', { name: stockMessages.en['stock.doc.inspection.save'] }))
    await waitFor(() =>
      expect(screen.getByText(stockMessages.en['stock.doc.error.textTooLong'])).toBeInTheDocument(),
    )
    expect(inspectionCalls()).toHaveLength(0)
  })

  it('a damaged quantity above 25 bytes is refused by the byte bound, not by the decimal check', async () => {
    fakeServer()
    renderStock(FORM, withInspect)
    await pickReceipt()
    fireEvent.change(screen.getByTestId('inspection-damaged-1'), { target: { value: 'x'.repeat(26) } })
    fireEvent.click(screen.getByRole('button', { name: stockMessages.en['stock.doc.inspection.save'] }))
    await waitFor(() =>
      expect(screen.getByTestId('inspection-line-1')).toHaveTextContent(stockMessages.en['stock.doc.error.textTooLong']),
    )
    expect(inspectionCalls()).toHaveLength(0)
  })
})

describe('REQ-949 the save', () => {
  it('is one call with the exact body of the server, and it lands on the read-only view', async () => {
    fakeServer()
    renderStock(FORM, withInspect)
    await pickReceipt()
    fireEvent.change(screen.getByTestId('inspection-damaged-1'), { target: { value: '1' } })
    fireEvent.change(screen.getByTestId('inspection-damaged-2'), { target: { value: '0' } })
    fireEvent.click(screen.getByRole('button', { name: stockMessages.en['stock.doc.inspection.save'] }))
    await waitFor(() => expect(inspectionCalls()).toHaveLength(1))
    expect(inspectionCalls()[0]).toEqual([
      INSPECTIONS,
      { receipt_document_id: 'r1', lines: [{ line_no: 1, damaged_quantity: '1' }, { line_no: 2, damaged_quantity: '0' }] },
    ])
    // The landing: the read-only view of the document that was saved (the receipt by its number). The wait is
    // for the VIEW and the number is read inside it: the picker of the form carries the number of the receipt
    // too (it is the option the person chose), and the form leaves with the save — so the text of the picker
    // answered the query before the landing was on the screen, and the element of the picker was detached from
    // the document by the time the assertion read it (the red of T-5380).
    const header = await screen.findByTestId('document-header')
    expect(await within(header).findByText('RCP-000042')).toBeInTheDocument()
    // The view is the view of the document that was saved (the inspection the server answered with).
    expect(within(header).getByText('INS-000001')).toBeInTheDocument()
  })

  it('an invalid form shows the error of every field that carries one and makes no call', async () => {
    fakeServer()
    renderStock(FORM, withInspect)
    await pickReceipt()
    fireEvent.click(screen.getByRole('button', { name: stockMessages.en['stock.doc.inspection.save'] }))
    // The damaged quantity of every line is empty: the error sits under its own field.
    await waitFor(() =>
      expect(screen.getByTestId('inspection-line-1')).toHaveTextContent(stockMessages.en['stock.doc.error.field_required']),
    )
    expect(screen.getByTestId('inspection-line-2')).toHaveTextContent(stockMessages.en['stock.doc.error.field_required'])
    expect(inspectionCalls()).toHaveLength(0)
  })

  it('a refusal of the server is shown in the words of the catalogue', async () => {
    fakeServer({ save: () => Promise.reject({ status: 422, details: { reason: 'receipt_not_found' } }) })
    renderStock(FORM, withInspect)
    await pickReceipt()
    fireEvent.change(screen.getByTestId('inspection-damaged-1'), { target: { value: '1' } })
    fireEvent.change(screen.getByTestId('inspection-damaged-2'), { target: { value: '0' } })
    fireEvent.click(screen.getByRole('button', { name: stockMessages.en['stock.doc.inspection.save'] }))
    expect(await screen.findByText(stockMessages.en['stock.doc.error.receipt_not_found'])).toBeInTheDocument()
  })
})

describe('REQ-949 the arrangement of the document form', () => {
  it('the tabs arrangement shows the tab list, so the lines of the receipt are reachable', async () => {
    fakeServer({ layout: 'tabs' })
    renderStock(FORM, withInspect)
    // The tab list of the document form: without it the tabs arrangement hides the lines pane (the damaged
    // quantity of every line) and there is no way to reach it.
    const tabs = await screen.findByTestId('document-tabs')
    expect(within(tabs).getByTestId('document-tab-header')).toBeInTheDocument()
    expect(within(tabs).getByTestId('document-tab-lines')).toBeInTheDocument()
    await pickReceipt()
    // The Lines tab carries the count of the lines of the receipt.
    expect(within(tabs).getByTestId('document-tab-lines')).toHaveTextContent('2')
  })

  it('the Lines tab carries the problems of the lines of the receipt', async () => {
    fakeServer({ layout: 'tabs' })
    renderStock(FORM, withInspect)
    const tabs = await screen.findByTestId('document-tabs')
    await pickReceipt()
    fireEvent.click(screen.getByRole('button', { name: stockMessages.en['stock.doc.inspection.save'] }))
    // The damaged quantity of every line is empty: the Lines tab says how many problems it holds.
    await waitFor(() =>
      expect(within(tabs).getByTestId('document-tab-lines-problems')).toHaveTextContent('2'),
    )
  })

  it('the row arrangement shows no tab list (the panes stand side by side)', async () => {
    fakeServer({ layout: 'row' })
    renderStock(FORM, withInspect)
    await screen.findByTestId('inspection-form')
    expect(screen.queryByTestId('document-tabs')).not.toBeInTheDocument()
  })
})
