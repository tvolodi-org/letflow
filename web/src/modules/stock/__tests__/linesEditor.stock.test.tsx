// @vitest-environment jsdom
/** T-1448 S1-S5: the lines editor on the stock documents (adapter of LFLinesEditor).
 *  IP1-IP3 (T-3809, moved here from the deleted SearchSelect.test.tsx of REQ-965): the default place of an item
 *  and the scan that proposes it. They are cases of the LINES EDITOR, not of the component that left the
 *  product, so they belong to the file that proves the editor. */
import { readFileSync } from 'node:fs'
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, screen, waitFor, within } from '@testing-library/react'
import {DOCS, LIST, MASTERS, addFirstLine, fakeDocument, fakeMasters, pickItem, pickOption, queryBodies, rec, renderStock, stockDoc, withPost } from './stockTestKit'
import { incrementQuantity, itemPlace, scanLines } from '../documents/LinesEditor'
import { buildCatalog, toLeItem } from '../documents/linesCatalog'
import { emptyLine } from '../documents/documentsModel'

expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid-stock' }, isAuthenticated: true }),
}))
const clientMock = vi.hoisted(() => ({ post: vi.fn(), patch: vi.fn(), get: vi.fn(), put: vi.fn(), delete: vi.fn(), postWithHeaders: vi.fn() }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))

beforeEach(() => {
  for (const m of Object.values(clientMock)) m.mockReset()
  fakeMasters(clientMock)
  clientMock.get.mockResolvedValue({ rows: [], next_cursor: null })
  clientMock.postWithHeaders.mockResolvedValue(stockDoc())
  localStorage.clear()
})
afterEach(() => cleanup())

const headers = () => screen.getAllByRole('columnheader').map((h) => h.textContent ?? '')
/** REQ-848: create now calls postWithHeaders (body is at index 1). */
const created = () => clientMock.postWithHeaders.mock.calls.filter(([p]: string[]) => p === DOCS) as [string, Record<string, unknown>][]

describe('S1 columns per document kind', () => {
  const COMMON = ['Line', 'Item', 'Lot', 'Quantity, unit']
  const cases: [string, string[]][] = [
    ['receipt', [...COMMON, 'Unit price', 'Line value']],
    ['issue', COMMON],
    ['write_off', COMMON],
    ['transfer', COMMON],
    ['hand_over', COMMON],
    ['return', COMMON],
    ['opening', [...COMMON, 'Storage place', 'Responsible', 'Real receipt date', 'Unit price', 'Line value']],
  ]
  it.each(cases)('%s: the grid has the columns of its kind and an action cell', async (kind, expected) => {
    renderStock(`${LIST}/new?kind=${kind}`, withPost)
    await addFirstLine()
    const got = headers()
    expect(got.slice(0, expected.length)).toEqual(expected)
    expect(got).toHaveLength(expected.length + 1) // + the sr-only actions header
  })

  it('a receipt shows the sum of the line values in the footer under the value column', async () => {
    renderStock(`${LIST}/new?kind=receipt`, withPost)
    const row = await addFirstLine()
    fireEvent.change(within(row).getByLabelText('Line value'), { target: { value: '2.5' } })
    expect(screen.getByTestId('lines-editor').querySelector('tfoot')).toHaveTextContent('2.5')
  })
})

describe('S2 line by line sends the same body as the grid', () => {
  it('an issue saved in the one-line form posts the line exactly like a grid row', async () => {
    localStorage.setItem('lf.linesMode.stock-documents.lines', 'form')
    clientMock.postWithHeaders.mockResolvedValue(stockDoc({ id: 'dn' }))
    renderStock(`${LIST}/new?kind=issue`, withPost)
    await screen.findByTestId('document-form')
    fireEvent.click(await screen.findByRole('button', { name: 'Add line' }))
    await waitFor(() => {
      const input = screen.getByLabelText('Item')
      fireEvent.change(input, { target: { value: 'Bolt M8' } })
      fireEvent.blur(input)
      expect(screen.getByText('pcs')).toBeInTheDocument()
    })
    fireEvent.change(screen.getByLabelText('Quantity'), { target: { value: '3' } })
    fireEvent.click(screen.getByRole('button', { name: 'Save and close' }))
    expect(screen.getByTestId('line-saved-row')).toBeInTheDocument()
    // header fields come from the form; the lines part of the body is what is compared
    // REQ-965: the pickers of the header are the shared picker; the option is chosen from its list.
    const header = screen.getByTestId('document-form')
    await pickOption('stock-picker-org-unit', 'u1', header)
    await pickOption('stock-picker-location', 'l1', header)
    await pickOption('stock-picker-responsible', 'e1', header)
    fireEvent.change(screen.getByLabelText('Event time, date'), { target: { value: '2026-11-04' } })
    fireEvent.change(screen.getByLabelText('Event time, time'), { target: { value: '10:00' } })
    fireEvent.click(screen.getByRole('button', { name: 'Save draft' }))
    await waitFor(() => expect(created()).toHaveLength(1))
    expect(created()[0]![1]['lines']).toEqual([{ catalog_item_id: 'i1', catalog_uom_id: 'm1', quantity: '3' }])
  })
})

describe('S3 posted document view', () => {
  it('150 lines mount only a window of rows', async () => {
    const lines = Array.from({ length: 150 }, (_, i) => ({ line_id: `l${i}`, line_no: i + 1, catalog_item_id: 'i1', catalog_uom_id: 'm1', quantity: '1.000000000' }))
    fakeDocument(clientMock, stockDoc({ id: 'dp', state: 'posted', number: 'RC-9', lines }))
    renderStock(`${LIST}/dp`, withPost)
    await screen.findByTestId('document-lines')
    const rows = screen.getAllByTestId('line-row')
    expect(rows.length).toBeLessThanOrEqual(30)
    expect(rows.length).toBeGreaterThan(0)
    expect(screen.getByTestId('lines-scroll')).toHaveAttribute('aria-rowcount', '151')
    expect(screen.queryByLabelText('Scan field')).not.toBeInTheDocument()
  })

  it('the posted grid shows the place and the responsible the way the picker of the cell shows them (REQ-965)', async () => {
    fakeMasters(clientMock, {
      ...MASTERS,
      location_node: [rec('l1', { code: 'RACK-01', name: 'Shelf A' })],
      org_employee: [rec('e1', { code: 'E-1', full_name: 'Aigul B.' })],
    })
    const lines = [{ line_id: 'x1', line_no: 1, catalog_item_id: 'i1', catalog_uom_id: 'm1', quantity: '1.000000000', location_id: 'l1', responsible_id: 'e1' }]
    fakeDocument(clientMock, stockDoc({ id: 'dp', kind: 'opening', state: 'posted', number: 'OC-9', lines }))
    renderStock(`${LIST}/dp`, withPost)
    await screen.findByTestId('document-lines')
    const row = screen.getAllByTestId('line-row')[0]!
    // The name first and the code small (rule 17) -- the same words the picker of the cell draws.
    expect(within(row).getByText('Shelf A').parentElement?.textContent).toBe('Shelf A\u2013RACK-01')
    expect(within(row).getByText('Aigul B.').parentElement?.textContent).toBe('Aigul B.\u2013E-1')
  })
})

describe('S4 catalog and lots', () => {
  it('lots are asked per item present in the lines, never for a blank row', async () => {
    const doc = stockDoc({
      id: 'd1',
      lines: [
        { line_id: 'a', line_no: 1, catalog_item_id: 'i1', catalog_uom_id: 'm1', quantity: '1' },
        { line_id: 'b', line_no: 2, catalog_item_id: 'i1', catalog_uom_id: 'm1', quantity: '2' },
        { line_id: 'c', line_no: 3, catalog_item_id: 'i2', catalog_uom_id: 'm1', quantity: '3' },
      ],
    })
    fakeDocument(clientMock, doc)
    renderStock(`${LIST}/d1`, withPost)
    fireEvent.click(await screen.findByRole('button', { name: 'Edit' }))
    await screen.findAllByTestId('line-editor-row')
    await waitFor(() => expect(queryBodies(clientMock, 'catalog_lot').length).toBeGreaterThan(0))
    const items = queryBodies(clientMock, 'catalog_lot').map((b) => JSON.stringify(b['filters']))
    expect(items.every((f) => f.includes('"item_id"'))).toBe(true)
    expect(new Set(items).size).toBe(2)
  })

  it('the catalog resolves a code, "CODE – Title", a barcode and a unique title; suggest gives at most 8', () => {
    const opts = Array.from({ length: 12 }, (_, i) => ({ value: `i${i}`, label: '', fields: { code: `C-${i}`, name: `Part ${i}`, base_uom_id: 'm1', barcode: `46${i}`, tracking_policy: i === 0 ? 'none' : 'lot' } }))
    const c = buildCatalog(opts)
    expect(c.resolve('c-3')?.id).toBe('i3')
    expect(c.resolve('C-4 – Part 4')?.id).toBe('i4')
    expect(c.resolve('465')?.id).toBe('i5')
    expect(c.resolve('part 6')?.id).toBe('i6')
    expect(c.resolve('nope')).toBeNull()
    expect(c.suggest('part')).toHaveLength(8)
    expect(c.byId('i0')?.lotTracked).toBe(false)
    expect(c.byId('i1')?.lotTracked).toBe(true)
  })

  it('scan: +1 on the first line of the item, else a new line with quantity 1 and the base unit', () => {
    const c = buildCatalog([{ value: 'i1', label: '', fields: { code: 'B', name: 'Bolt', base_uom_id: 'm1' } }])
    const empty = { itemId: '', uomId: '', lotId: '', quantity: '', unitPrice: '', lineValue: '', locationId: '', responsibleId: '', receivedOn: '', externalRefSystem: '', externalRefId: '' }
    const added = scanLines('B', [], c.resolve)
    expect(added.status).toBe('new')
    expect(added.lines[0]).toMatchObject({ itemId: 'i1', uomId: 'm1', quantity: '1' })
    const again = scanLines('B', [{ ...empty, itemId: 'i1', uomId: 'm1', quantity: '2.5' }], c.resolve)
    expect(again).toMatchObject({ status: 'inc', index: 0, qty: '3.5' })
    expect(scanLines('X', [], c.resolve).status).toBe('unknown')
    expect(incrementQuantity('')).toBe('1')
  })
})

/** T-3809: the item carries a default place; the editor proposes it on a line that has none. */
describe('the default place of an item', () => {
  const locs = [{ value: 'L1' }]
  it('IP1 reads default_location_id from the item picker fields', () => {
    expect(toLeItem({ value: 'i1', label: 'x', fields: { code: 'A', name: 'a', default_location_id: 'L1' } }).defaultLocationId).toBe('L1')
  })
  it('IP2 proposes it on an empty place only, for an active place of a kind with a place column', () => {
    const item = { defaultLocationId: 'L1' }
    // An empty place of a kind that has a place column: the default place is proposed.
    expect(itemPlace(item, '', true, locs)).toEqual({ locationId: 'L1' })
    // A place the user chose is never replaced.
    expect(itemPlace(item, 'L9', true, locs)).toEqual({})
    // A kind without a place column proposes nothing.
    expect(itemPlace(item, '', false, locs)).toEqual({})
    // A default place that is not an active place of the tenant proposes nothing.
    expect(itemPlace(item, '', true, [])).toEqual({})
    // An item without a default place proposes nothing.
    expect(itemPlace(null, '', true, locs)).toEqual({})
  })
})

/** T-3809: the scan of a code proposes the default place of the item it found. */
describe('the scan applies the default place', () => {
  const resolve = (c: string) => (c === 'B' ? { id: 'i1', unitId: 'm1', defaultLocationId: 'L1' } : null)
  const place = (it: { defaultLocationId?: string }) => itemPlace(it, '', true, [{ value: 'L1' }])
  it('IP3 a new scanned line gets the place; an incremented line keeps its own', () => {
    expect(scanLines('B', [], resolve, place).lines[0]!.locationId).toBe('L1')
    const kept = { ...emptyLine(), itemId: 'i1', quantity: '2', locationId: 'L9' }
    expect(scanLines('B', [kept], resolve, place).lines[0]!.locationId).toBe('L9')
  })
})

describe('S5 the line limit lives in one place', () => {
  const read = (rel: string) => readFileSync(new URL(rel, import.meta.url), 'utf8')
  it('MAX_LINES is declared once and the adapter and the message use it', () => {
    const model = read('../documents/documentsModel.ts')
    expect(model.match(/export const MAX_LINES = \d+/g)).toHaveLength(1)
    const adapter = read('../documents/LinesEditor.tsx')
    expect(adapter).toContain('max={MAX_LINES}')
    expect(adapter).not.toMatch(/\b100\b/)
    const msgs = read('../documents/documentsMessages.ts')
    expect(msgs.match(/'stock\.doc\.error\.lines_count': `[^`]*\$\{MAX_LINES\}[^`]*`/g)).toHaveLength(3)
  })
  it('the maximum message names the limit', async () => {
    renderStock(`${LIST}/new?kind=issue`, withPost)
    const row = await addFirstLine()
    await pickItem(row, 'i1')
    expect(screen.getByText('1 of 1000 lines')).toBeInTheDocument()
  })
})

/** T-5604: a blank line nobody has filled is not a saved line, so the badge of the lines and the counter
 *  of the editor say the same number. */
describe('T-5604 the badge of the lines and the counter of the editor say the same', () => {
  it('an empty document says 0 in the badge of the lines and 0 in the counter', async () => {
    renderStock(`${LIST}/new?kind=receipt`, withPost)
    const card = await screen.findByTestId('lines-card')
    expect(card.querySelector('.lf-count')?.textContent).toBe('0')
    expect(screen.getByTestId('lines-editor').querySelector('.lf-le__count')?.textContent).toBe('0 of 1000 lines')
  })

  it('a document with a filled line says 1 in the badge of the lines and 1 in the counter', async () => {
    renderStock(`${LIST}/new?kind=receipt`, withPost)
    const row = await addFirstLine()
    await pickItem(row, 'i1')
    const card = await screen.findByTestId('lines-card')
    expect(card.querySelector('.lf-count')?.textContent).toBe('1')
    expect(screen.getByTestId('lines-editor').querySelector('.lf-le__count')?.textContent).toBe('1 of 1000 lines')
  })
})
