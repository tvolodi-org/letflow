// @vitest-environment jsdom
/** T-3454 (owner D-222 option B): the inspection document type in the document screen: the kind and its name in
 *  every shipped language, the message of every refusal of the inspection route, the read-only view of a saved
 *  inspection (the receipt it names, the received and the damaged quantity of every line, the cancel that frees
 *  the receipt for a new inspection) and the pure model of the inspection. */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, screen, waitFor, within } from '@testing-library/react'
import { useUiLocaleStore } from '@/i18n/uiLocaleStore'
import { stockMessages } from '../stockMessages'
import { DOC_KINDS, INSPECTION_REASONS, actionsFor } from '../documents/documentsModel'
import {
  buildInspectionBody,
  compareDecimals,
  emptyInspectionForm,
  inspectionLines,
  NOTE_MAX,
  QUANTITY_MAX,
  validateInspection,
} from '../inspection/inspectionModel'
import { DOCS, LIST, fakeMasters, postsTo, renderStock, stockDoc, withPost, withReverse } from './stockTestKit'

expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid-stock' }, isAuthenticated: true }),
}))
const clientMock = vi.hoisted(() => ({ post: vi.fn(), patch: vi.fn(), get: vi.fn(), put: vi.fn(), delete: vi.fn() }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))

/** The receipt an inspection names: two lines, the quantities the inspector writes the damage of. */
const RECEIPT = {
  ...stockDoc({
    id: 'r1', kind: 'receipt', state: 'issued', number: 'RCP-000042',
    lines: [
      { line_id: 'x1', line_no: 1, catalog_item_id: 'i1', catalog_uom_id: 'm1', catalog_lot_id: 't1', quantity: '3.000000000' },
      { line_id: 'x2', line_no: 2, catalog_item_id: 'i2', catalog_uom_id: 'm1', catalog_lot_id: null, quantity: '5.000000000' },
    ],
  }),
}

/** A saved inspection: it names the receipt and the issued version of it, and every line carries the received
 *  quantity and the damaged one. */
const INSPECTION = {
  ...stockDoc({
    id: 'ins1', kind: 'inspection', state: 'issued', number: 'INS-000001',
    receipt_document_id: 'r1', receipt_version_no: 2,
    lines: [
      { line_id: 'y1', line_no: 1, catalog_item_id: 'i1', catalog_uom_id: 'm1', catalog_lot_id: 't1', received_quantity: '3.000000000', damaged_quantity: '1.000000000' },
    ],
  }),
}

/** The saved inspection and the receipt it names. */
function fakeInspection() {
  clientMock.get.mockImplementation(async (path: string) => {
    if (path === `${DOCS}/ins1`) return INSPECTION
    if (path === `${DOCS}/r1`) return RECEIPT
    if (path === DOCS) return { next_cursor: null, rows: [] }
    return { rows: [], next_cursor: null }
  })
}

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
  it('is not created by the standard document form (it is saved and issued by its own route)', async () => {
    renderStock(`${LIST}/new`, withPost)
    const form = await screen.findByTestId('document-form')
    const options = within(within(form).getByLabelText('Kind')).getAllByRole('option').map((o) => o.textContent)
    expect(options).not.toContain(stockMessages.en['stock.doc.kind.inspection'])
  })
})

describe('T-3454 the read-only view of an inspection', () => {
  it('shows the received and the damaged quantity of every line', async () => {
    fakeInspection()
    renderStock(`${LIST}/ins1`, withPost)
    expect(await screen.findByText(stockMessages.en['stock.doc.inspection.receivedQuantity'])).toBeInTheDocument()
    expect(screen.getByText(stockMessages.en['stock.doc.inspection.damagedQuantity'])).toBeInTheDocument()
    // The receipt of the inspection is named by its number, not by an id.
    expect(await screen.findByText('RCP-000042')).toBeInTheDocument()
  })

  it('offers the cancel of an issued inspection (it frees the receipt for a new one)', async () => {
    fakeInspection()
    renderStock(`${LIST}/ins1`, withReverse)
    fireEvent.click(await screen.findByRole('button', { name: 'Cancel document' }))
    fireEvent.change(screen.getByLabelText('Reason text'), { target: { value: 'wrong count' } })
    fireEvent.click(screen.getByTestId('reason-dialog-confirm'))
    await waitFor(() =>
      expect(postsTo(clientMock, 'ins1/cancel')).toEqual([[`${DOCS}/ins1/cancel`, { reason: 'wrong count' }]]),
    )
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
  it('an issued inspection can be cancelled and nothing else (it posts nothing)', () => {
    const reverse = (a: string) => a === 'StockReverse'
    expect(actionsFor('issued', reverse, 'inspection')).toMatchObject({
      cancel: true, reverse: false, issue: false, edit: false, retry: false, waiting: false,
    })
    expect(actionsFor('posted', reverse, 'inspection').cancel).toBe(false)
    expect(actionsFor('issued', () => false, 'inspection').cancel).toBe(false)
  })
})
