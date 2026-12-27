// @vitest-environment jsdom
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, screen, waitFor } from '@testing-library/react'
import { useUiLocaleStore } from '@/i18n/uiLocaleStore'
import { stockMessages } from '../stockMessages'
import { DOCS, LIST, MASTERS, renderStock, stockDoc, withInspect } from './stockTestKit'

expect.extend(jestDomMatchers)
vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid-stock' }, isAuthenticated: true }),
}))
const clientMock = vi.hoisted(() => ({ post: vi.fn(), patch: vi.fn(), get: vi.fn(), put: vi.fn(), delete: vi.fn() }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))

type Clause = { field: string; op: string; value?: unknown }
const RECEIPT = { ...stockDoc({ id: 'r1', kind: 'receipt', state: 'issued', number: 'RCP-000042', lines: [
  { line_id: 'x1', line_no: 1, catalog_item_id: 'i1', catalog_uom_id: 'm1', catalog_lot_id: 't1', quantity: '3.000000000' },
] }) }
const INSPECTION = { ...stockDoc({ id: 'ins1', kind: 'inspection', state: 'issued', number: 'INS-000001', receipt_document_id: 'r1', receipt_version_no: 2, lines: [] }) }

beforeEach(() => {
  for (const m of Object.values(clientMock)) m.mockReset()
  useUiLocaleStore.getState().setLocaleTransient('en')
})
afterEach(() => cleanup())

describe('debug', () => {
  it('dumps the dom after the save', async () => {
    clientMock.get.mockImplementation(async (path: string) => {
      if (path === DOCS) return { next_cursor: null, rows: [] }
      if (path === `${DOCS}/r1`) return RECEIPT
      if (path === `${DOCS}/ins1`) return INSPECTION
      return { rows: [], next_cursor: null }
    })
    clientMock.post.mockImplementation(async (path: string, body: Record<string, unknown>) => {
      if (path === '/api/v1/entities/query') {
        const filters = (body['filters'] ?? []) as Clause[]
        const ids = filters.find((f) => f.field === 'record_id' && f.op === 'in')?.value as string[] | undefined
        return { items: (MASTERS[body['entity_type'] as string] ?? []).filter((r) => !ids || ids.includes(r.record_id)), next_cursor: null }
      }
      if (path === '/api/v1/modules/stock/inspections') return INSPECTION
      return {}
    })
    renderStock(`${LIST}/new?kind=inspection`, withInspect)
    const picker = await screen.findByLabelText(stockMessages.en['stock.doc.inspection.receipt'])
    fireEvent.change(picker, { target: { value: 'r1' } })
    await screen.findByTestId('inspection-line-1')
    fireEvent.click(screen.getByRole('button', { name: stockMessages.en['stock.doc.inspection.save'] }))
    await waitFor(() => expect(clientMock.post.mock.calls.some(([p]) => p === '/api/v1/modules/stock/inspections')).toBe(true))
    await new Promise((r) => setTimeout(r, 500))
    console.log('GET CALLS', JSON.stringify(clientMock.get.mock.calls.map(([p]) => p)))
    console.log('HTML', document.body.innerHTML.slice(0, 4000))
  })
})
