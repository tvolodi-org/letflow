// @vitest-environment jsdom
/** T-3454 (owner D-222 option B): the web form of the inspection of one issued receipt: the kind in the list, the
 *  receipt picker, one damaged quantity per receipt line, the body of `POST /inspections`, the refusals of the
 *  server and the read-only view of the saved inspection. */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, screen, waitFor, within } from '@testing-library/react'
import { useUiLocaleStore } from '@/i18n/uiLocaleStore'
import { stockMessages } from '../stockMessages'
import { DOC_KINDS, INSPECTION_REASONS } from '../documents/documentsModel'
import {
  buildInspectionBody,
  compareDecimals,
  emptyInspectionForm,
  inspectionLines,
  NOTE_MAX,
  QUANTITY_MAX,
  validateInspection,
} from '../inspection/inspectionModel'
import { LIST, fakeMasters, refusal, renderStock, stockDoc, withPost } from './stockTestKit'

expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid-stock' }, isAuthenticated: true }),
}))
const clientMock = vi.hoisted(() => ({ post: vi.fn(), patch: vi.fn(), get: vi.fn(), put: vi.fn(), delete: vi.fn() }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))

const DOCS = '/api/v1/modules/stock/documents'
const INSPECTIONS = '/api/v1/modules/stock/inspections'

const RECEIPT = {
  ...stockDoc({
    id: 'r1', kind: 'receipt', state: 'issued', number: 'RCP-000042',
    lines: [
      { line_id: 'x1', line_no: 1, catalog_item_id: 'i1', catalog_uom_id: 'm1', catalog_lot_id: 't1', quantity: '3.000000000' },
      { line_id: 'x2', line_no: 2, catalog_item_id: 'i2', catalog_uom_id: 'm1', catalog_lot_id: null, quantity: '5.000000000' },
    ],
  }),
}

/** The receipts the picker offers and the receipt one of them opens. */
function fakeReceipts(client: typeof clientMock, doc: unknown = RECEIPT) {
  client.get.mockImplementation(async (path: string) => {
    if (path === DOCS) {
      return { next_cursor: null, rows: [{ id: 'r1', kind: 'receipt', state: 'issued', number: 'RCP-000042', org_unit_id: 'u1', event_time: '2026-11-04T05:00:00Z' }] }
    }
    if (path === `${DOCS}/r1`) return doc
    return { rows: [], next_cursor: null }
  })
}

const inspectionPosts = () => clientMock.post.mock.calls.filter(([p]) => p === INSPECTIONS)

/** The receipt picker of the form, once the issued receipts arrived. */
async function receiptSelect(): Promise<HTMLSelectElement> {
  const picker = await screen.findByTestId('inspection-receipt')
  await waitFor(() => expect(within(picker).getByRole('option', { name: 'RCP-000042' })).toBeInTheDocument())
  return within(picker).getByRole('combobox') as HTMLSelectElement
}

beforeEach(() => {
  for (const m of Object.values(clientMock)) m.mockReset()
  fakeMasters(clientMock)
  fakeReceipts(clientMock)
  window.localStorage.clear()
  useUiLocaleStore.getState().setLocaleTransient('en')
})
afterEach(() => {
  cleanup()
  window.localStorage.clear()
  useUiLocaleStore.getState().reloadFromEnvironment()
})

describe('T-3454 the inspection kind in the list', () => {
  it('is one of the document kinds and has a name in every shipped language', () => {
    expect(DOC_KINDS).toContain('inspection')
    for (const l of ['en', 'ru', 'kk'] as const) {
      expect(stockMessages[l]['stock.doc.kind.inspection'], l).toBeTruthy()
    }
    for (const l of ['ru', 'kk'] as const) {
      expect(stockMessages[l]['stock.doc.kind.inspection'], l).not.toBe(stockMessages.en['stock.doc.kind.inspection'])
    }
  })
  it('has a message for every refusal of the inspection route', () => {
    for (const l of ['en', 'ru', 'kk'] as const) {
      for (const r of INSPECTION_REASONS) expect(stockMessages[l][`stock.doc.error.${r}`], `${l} ${r}`).toBeTruthy()
    }
  })
  it('is offered by the New menu of the document screen', async () => {
    renderStock(LIST, withPost)
    fireEvent.click(await screen.findByTestId('document-new'))
    expect((await screen.findAllByText(stockMessages.en['stock.doc.kind.inspection'])).length).toBeGreaterThan(0)
  })
})

describe('T-3454 the inspection form', () => {
  it('offers the issued receipts and no receipt line before one is chosen', async () => {
    renderStock(`${LIST}/new?kind=inspection`, withPost)
    const picker = await screen.findByTestId('inspection-receipt')
    await waitFor(() => expect(within(picker).getByRole('option', { name: 'RCP-000042' })).toBeInTheDocument())
    expect(screen.getByTestId('inspection-lines')).toHaveTextContent(stockMessages.en['stock.doc.inspection.pickReceipt'])
  })

  it('shows one damaged quantity field per receipt line', async () => {
    renderStock(`${LIST}/new?kind=inspection`, withPost)
    const picker = await receiptSelect()
    fireEvent.change(picker, { target: { value: 'r1' } })
    expect(await screen.findByTestId('inspection-damaged-1')).toBeInTheDocument()
    expect(screen.getByTestId('inspection-damaged-2')).toBeInTheDocument()
    // The received quantity of the receipt is shown, the inspector only writes the damaged one.
    expect(screen.getByText(/Received quantity: 3/)).toBeInTheDocument()
  })

  it('saves the receipt, the note and one damaged quantity per line', async () => {
    clientMock.post.mockImplementation(async (path: string) => {
      if (path === INSPECTIONS) return { id: 'ins1', kind: 'inspection', state: 'issued', number: 'INS-000001', lines: [] }
      return {}
    })
    renderStock(`${LIST}/new?kind=inspection`, withPost)
    const picker = await receiptSelect()
    fireEvent.change(picker, { target: { value: 'r1' } })
    const one = await screen.findByTestId('inspection-damaged-1')
    fireEvent.change(one, { target: { value: '1' } })
    fireEvent.change(await screen.findByTestId('inspection-damaged-2'), { target: { value: '0' } })
    fireEvent.change(screen.getByTestId('inspection-note'), { target: { value: 'Two boxes wet' } })
    fireEvent.click(screen.getByTestId('inspection-save'))
    await waitFor(() => expect(inspectionPosts()).toHaveLength(1))
    expect(inspectionPosts()[0]![1]).toEqual({
      receipt_document_id: 'r1',
      note: 'Two boxes wet',
      lines: [
        { line_no: 1, damaged_quantity: '1' },
        { line_no: 2, damaged_quantity: '0' },
      ],
    })
  })

  it('refuses a damaged quantity above the received one and sends nothing', async () => {
    renderStock(`${LIST}/new?kind=inspection`, withPost)
    const picker = await receiptSelect()
    fireEvent.change(picker, { target: { value: 'r1' } })
    fireEvent.change(await screen.findByTestId('inspection-damaged-1'), { target: { value: '4' } })
    fireEvent.change(screen.getByTestId('inspection-damaged-2'), { target: { value: '0' } })
    fireEvent.click(screen.getByTestId('inspection-save'))
    expect(await screen.findByText(stockMessages.en['stock.doc.error.damaged_exceeds_received'])).toBeInTheDocument()
    expect(inspectionPosts()).toHaveLength(0)
  })

  it('refuses an empty damaged quantity (every line needs a number, 0 included)', async () => {
    renderStock(`${LIST}/new?kind=inspection`, withPost)
    const picker = await receiptSelect()
    fireEvent.change(picker, { target: { value: 'r1' } })
    fireEvent.change(await screen.findByTestId('inspection-damaged-1'), { target: { value: '1' } })
    fireEvent.click(screen.getByTestId('inspection-save'))
    expect(await screen.findByText(stockMessages.en['stock.doc.error.field_required'])).toBeInTheDocument()
    expect(inspectionPosts()).toHaveLength(0)
  })

  it('shows the refusal of the server in the banner', async () => {
    clientMock.post.mockImplementation(async (path: string) => {
      if (path === INSPECTIONS) throw refusal(422, 'receipt_already_inspected')
      return {}
    })
    renderStock(`${LIST}/new?kind=inspection`, withPost)
    const picker = await receiptSelect()
    fireEvent.change(picker, { target: { value: 'r1' } })
    fireEvent.change(await screen.findByTestId('inspection-damaged-1'), { target: { value: '0' } })
    fireEvent.change(screen.getByTestId('inspection-damaged-2'), { target: { value: '0' } })
    fireEvent.click(screen.getByTestId('inspection-save'))
    expect(await screen.findByText(stockMessages.en['stock.doc.error.receipt_already_inspected'])).toBeInTheDocument()
  })

  it('shows the damaged-quantity message of the server (0 is a number on this route)', async () => {
    clientMock.post.mockImplementation(async (path: string) => {
      if (path === INSPECTIONS) throw refusal(422, 'quantity_invalid', { line_no: 1, field: 'damaged_quantity' })
      return {}
    })
    renderStock(`${LIST}/new?kind=inspection`, withPost)
    const picker = await receiptSelect()
    fireEvent.change(picker, { target: { value: 'r1' } })
    fireEvent.change(await screen.findByTestId('inspection-damaged-1'), { target: { value: '0' } })
    fireEvent.change(screen.getByTestId('inspection-damaged-2'), { target: { value: '0' } })
    fireEvent.click(screen.getByTestId('inspection-save'))
    // The refusal names the first line, so it stands on that line, not in the banner.
    expect(await screen.findByText(stockMessages.en['stock.doc.error.damaged_quantity_invalid'])).toBeInTheDocument()
    expect(screen.queryByText(stockMessages.en['stock.doc.error.quantity_invalid'])).not.toBeInTheDocument()
  })

  it('shows a refusal that names a line the form has no field for in the banner', async () => {
    clientMock.post.mockImplementation(async (path: string) => {
      // The receipt gained a line between the read and the write: the server names a line the form does not show.
      if (path === INSPECTIONS) throw refusal(422, 'lines_incomplete', { line_no: 3 })
      return {}
    })
    renderStock(`${LIST}/new?kind=inspection`, withPost)
    const picker = await receiptSelect()
    fireEvent.change(picker, { target: { value: 'r1' } })
    fireEvent.change(await screen.findByTestId('inspection-damaged-1'), { target: { value: '0' } })
    fireEvent.change(screen.getByTestId('inspection-damaged-2'), { target: { value: '0' } })
    fireEvent.click(screen.getByTestId('inspection-save'))
    // The refusal is shown: it must not land on a field that does not exist and vanish.
    expect(await screen.findByText(stockMessages.en['stock.doc.error.lines_incomplete'])).toBeInTheDocument()
  })
})

describe('T-3454 the read-only view of an inspection', () => {
  it('shows the received and the damaged quantity of every line', async () => {
    const doc = {
      ...stockDoc({
        id: 'ins1', kind: 'inspection', state: 'issued', number: 'INS-000001',
        receipt_document_id: 'r1', receipt_version_no: 2,
        lines: [
          { line_id: 'y1', line_no: 1, catalog_item_id: 'i1', catalog_uom_id: 'm1', catalog_lot_id: 't1', received_quantity: '3.000000000', damaged_quantity: '1.000000000' },
        ],
      }),
    }
    clientMock.get.mockImplementation(async (path: string) => {
      if (path === `${DOCS}/ins1`) return doc
      if (path === `${DOCS}/r1`) return RECEIPT
      if (path === DOCS) return { next_cursor: null, rows: [] }
      return { rows: [], next_cursor: null }
    })
    renderStock(`${LIST}/ins1`, withPost)
    expect(await screen.findByText(stockMessages.en['stock.doc.inspection.receivedQuantity'])).toBeInTheDocument()
    expect(screen.getByText(stockMessages.en['stock.doc.inspection.damagedQuantity'])).toBeInTheDocument()
    // The receipt of the inspection is named by its number, not by an id.
    expect(await screen.findByText('RCP-000042')).toBeInTheDocument()
  })
})

describe('T-3454 the pure model of the inspection', () => {
  it('builds the body of POST /inspections from the lines of the receipt', () => {
    const lines = inspectionLines(RECEIPT as never, { '1': '2' })
    const body = buildInspectionBody(lines, { ...emptyInspectionForm(), receiptId: 'r1', damaged: { '1': '2' } })
    expect(body).toEqual({ receipt_document_id: 'r1', lines: [{ line_no: 1, damaged_quantity: '2' }, { line_no: 2, damaged_quantity: '' }] })
  })
  it('compares decimals exactly', () => {
    expect(compareDecimals('1.10', '1.1')).toBe(0)
    expect(compareDecimals('1.10', '1.2')).toBe(-1)
    expect(compareDecimals('10', '9.999999999')).toBe(1)
  })
  it('refuses a damaged quantity that is not a decimal of zero or more', () => {
    const lines = inspectionLines(RECEIPT as never, { '1': '-1' })
    const errors = validateInspection(lines, { ...emptyInspectionForm(), receiptId: 'r1' })
    expect(errors['lines.0.damagedQuantity']).toBe('stock.doc.error.damaged_quantity_invalid')
  })
  it('bounds the note and the quantity in bytes before any per-character work (INV-8)', () => {
    // The server bounds both in bytes (`@note_max_bytes`, `@quantity_max_bytes` of `InspectionShape`).
    const lines = inspectionLines(RECEIPT as never, { '1': 'x'.repeat(QUANTITY_MAX + 1) })
    const errors = validateInspection(lines, { ...emptyInspectionForm(), receiptId: 'r1', note: 'n'.repeat(NOTE_MAX + 1) })
    expect(errors['lines.0.damagedQuantity']).toBe('stock.doc.error.textTooLong')
    expect(errors['note']).toBe('stock.doc.error.textTooLong')
    // One byte under the cap is not the byte bound that refuses it (the decimal check takes it).
    const under = validateInspection(inspectionLines(RECEIPT as never, { '1': 'x'.repeat(QUANTITY_MAX) }), {
      ...emptyInspectionForm(),
      receiptId: 'r1',
    })
    expect(under['lines.0.damagedQuantity']).toBe('stock.doc.error.damaged_quantity_invalid')
  })
})
