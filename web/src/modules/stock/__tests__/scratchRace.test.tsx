// @vitest-environment jsdom
/** SCRATCH — probe of the race of T-5380. Deleted before the round ends. */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, screen, waitFor } from '@testing-library/react'
import { useUiLocaleStore } from '@/i18n/uiLocaleStore'
import { stockMessages } from '../stockMessages'
import { DOCS, LIST, MASTERS, fakeMasters, renderStock, stockDoc, withInspect } from './stockTestKit'

expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid-stock' }, isAuthenticated: true }),
}))
const clientMock = vi.hoisted(() => ({ post: vi.fn(), patch: vi.fn(), get: vi.fn(), put: vi.fn(), delete: vi.fn() }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))

const INSPECTIONS = '/api/v1/modules/stock/inspections'
const FORM = `${LIST}/new?kind=inspection`

const RECEIPT = {
  ...stockDoc({
    id: 'r1', kind: 'receipt', state: 'issued', number: 'RCP-000042',
    lines: [
      { line_id: 'x1', line_no: 1, catalog_item_id: 'i1', catalog_uom_id: 'm1', catalog_lot_id: 't1', quantity: '3.000000000' },
      { line_id: 'x2', line_no: 2, catalog_item_id: 'i2', catalog_uom_id: 'm1', catalog_lot_id: null, quantity: '5.000000000' },
    ],
  }),
}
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

function fakeServer() {
  clientMock.get.mockImplementation(async (path: string, params?: Record<string, string>) => {
    if (path === '/api/v1/me/preferences') {
      return {
        preferences: {},
        effective: { 'ui.document_layout': 'row' },
        tenant_defaults: { 'ui.document_layout_default': 'row' },
      }
    }
    if (path === DOCS) {
      const state = params?.['state']
      return { next_cursor: null, rows: state === 'issued' ? [ISSUED_ROW] : state === 'posted' ? [POSTED_ROW] : [] }
    }
    if (path === `${DOCS}/r1`) return RECEIPT
    if (path === `${DOCS}/ins1`) return INSPECTION
    return { rows: [], next_cursor: null }
  })
  clientMock.post.mockImplementation(async (path: string, body: Record<string, unknown>) => {
    if (path === '/api/v1/entities/query') {
      const filters = (body['filters'] ?? []) as { field: string; op: string; value?: unknown }[]
      const ids = filters.find((f) => f.field === 'record_id' && f.op === 'in')?.value as string[] | undefined
      const items = (MASTERS[body['entity_type'] as string] ?? []).filter((r) => !ids || ids.includes(r.record_id))
      return { items, next_cursor: null }
    }
    if (path === INSPECTIONS) return INSPECTION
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

describe('probe', () => {
  it('what does findByText grab, and is it still in the document?', async () => {
    fakeServer()
    renderStock(FORM, withInspect)
    const picker = await screen.findByLabelText(stockMessages.en['stock.doc.inspection.receipt'])
    fireEvent.change(picker, { target: { value: 'r1' } })
    await screen.findByTestId('inspection-line-1')
    fireEvent.change(screen.getByTestId('inspection-damaged-1'), { target: { value: '1' } })
    fireEvent.change(screen.getByTestId('inspection-damaged-2'), { target: { value: '0' } })
    fireEvent.click(screen.getByRole('button', { name: stockMessages.en['stock.doc.inspection.save'] }))
    await waitFor(() => expect(inspectionCalls()).toHaveLength(1))
    const el = await screen.findByText('RCP-000042')
    console.log('PROBE tag=', el.tagName, 'connected=', el.isConnected, 'html=', el.outerHTML)
    console.log('PROBE in-document now=', document.body.contains(el))
    console.log('PROBE header present=', document.body.querySelectorAll('[data-testid="document-header"]').length)
    console.log('PROBE body text has RCP-000042=', document.body.textContent?.includes('RCP-000042'))
    expect(true).toBe(true)
  })
})
