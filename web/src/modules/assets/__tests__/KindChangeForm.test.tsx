// @vitest-environment jsdom
/** K5–K7 — T-1336 / C16: the draft form of a change of kind, create and edit, and a server refusal placed on its line
 *  in en, ru and kk (network mocked). */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, screen, waitFor, within } from '@testing-library/react'
import { DOCS, LIST, MASTERS, assetDoc, fakeDocument, fakeMasters, refusal, rec, renderAssets, withAll, withPost } from './registerTestKit'
import { choose } from './assetsPickerDriver'
import { assetsMessages } from '../assetsMessages'

expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid-assets' }, isAuthenticated: true }),
}))
const clientMock = vi.hoisted(() => ({ post: vi.fn(), get: vi.fn(), put: vi.fn(), delete: vi.fn() }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))

const NEW = `${LIST}/new?kind=kind_change`
const DATA = {
  ...MASTERS,
  catalog_item: [rec('i1', 'catalog_item', { code: 'CH', name: 'Chair', base_uom_id: 'm1', tracking_policy: 'none' })],
  catalog_uom: [rec('m1', 'catalog_uom', { code: 'pcs' })],
  catalog_lot: [],
}
const created = (): [string, Record<string, unknown>][] => clientMock.post.mock.calls.filter(([p]) => p === DOCS) as [string, Record<string, unknown>][]
const replaced = (): [string, Record<string, unknown>][] => clientMock.put.mock.calls as [string, Record<string, unknown>][]

function serve(saved: Record<string, unknown> = assetDoc({ id: 'dn', kind: 'kind_change', lines: [] })) {
  fakeMasters(clientMock, DATA)
  const masters = clientMock.post.getMockImplementation()!
  clientMock.post.mockImplementation(async (p: string, b: Record<string, unknown>) => (p === DOCS ? saved : masters(p, b)))
  clientMock.put.mockResolvedValue(saved)
  fakeDocument(clientMock, saved)
}
beforeEach(() => {
  for (const m of Object.values(clientMock)) m.mockReset()
  serve()
})
afterEach(() => cleanup())

const form = () => within(screen.getByTestId('document-form'))
// Waits for the form to render before the first sync access (slow shards).
const formReady = async () => within(await screen.findByTestId('document-form'))
const save = () => fireEvent.click(screen.getByRole('button', { name: 'Save' }))
async function fillHeader() {
  await formReady()
  fireEvent.change(form().getByLabelText('Time, date'), { target: { value: '2026-11-04' } })
  fireEvent.change(form().getByLabelText('Time, time'), { target: { value: '10:00' } })
  await choose('asset-doc-from-orgUnitId', 'u1')
}
async function fillLine() {
  fireEvent.click(await screen.findByRole('button', { name: 'Add line' }))
  const row = (await screen.findAllByTestId('line-editor-row'))[0]
  await waitFor(() => {
    const input = within(row).getByLabelText('Stock: item')
    fireEvent.change(input, { target: { value: 'CH' } })
    fireEvent.blur(input)
    expect((input as HTMLInputElement).value).toContain('CH')
  })
  const set = (label: string, value: string) => fireEvent.change(within(row).getByLabelText(label), { target: { value } })
  set('Stock: quantity', '5')
  await choose('asset-kc-stockLocation-ln-0-stockLocation', 'l1')
  await choose('asset-kc-stockResponsible-ln-0-stockResponsible', 'e1')
  set('Asset: inventory number', ' LV-1 ')
  set('Asset: name', 'Chair on desks')
  await choose('asset-kc-assetLocation-ln-0-assetLocation', 'l1')
  await choose('asset-kc-materialResponsible-ln-0-materialResponsible', 'e2')
  return row
}

describe('K5 create', () => {
  it('the header is unit, time, reason and note; Save posts kind_change with the 13 line keys and no card id', async () => {
    renderAssets(NEW, withPost)
    await fillHeader()
    expect(form().getByLabelText(/^Reason details/)).toBeInTheDocument()
    expect(form().queryByLabelText(/^(Location|Place)/)).not.toBeInTheDocument()
    fireEvent.change(form().getByLabelText(/^Reason details/), { target: { value: 'stock became assets' } })
    await fillLine()
    save()
    await waitFor(() => expect(created()).toHaveLength(1))
    expect(created()[0][1]).toEqual({
      kind: 'kind_change', org_unit_id: 'u1', reason_text: 'stock became assets', event_time: '2026-11-04T10:00:00+05:00',
      lines: [{
        catalog_item_id: 'i1', catalog_uom_id: 'm1', quantity: '5', stock_location_id: 'l1', stock_responsible_id: 'e1', target_kind: 'low_value',
        asset_org_unit_id: 'u1', asset_location_id: 'l1', material_responsible_id: 'e2', inventory_number: 'LV-1', asset_name: 'Chair on desks',
      }],
    })
  })
  it('an empty line is refused before the request', async () => {
    renderAssets(NEW, withPost)
    await fillHeader()
    save()
    expect(created()).toHaveLength(0)
  })
})

const SAVED = assetDoc({
  kind: 'kind_change', location_id: undefined, material_responsible_id: undefined, actual_user_id: undefined, reason_text: 'r', note: null,
  lines: [{
    line_id: 'x1', line_no: 1, quantity: '5.000000000', catalog_item_id: 'i1', catalog_uom_id: 'm1', catalog_lot_id: null, stock_location_id: 'l1',
    stock_responsible_id: 'e1', target_kind: 'low_value', asset_org_unit_id: 'u2', asset_location_id: 'l1', material_responsible_id: 'e2',
    actual_user_id: 'e1', inventory_number: 'LV-1', asset_name: 'Chair',
  }],
})

describe('K6 edit', () => {
  it('Save replaces the whole header and every line value, without the kind', async () => {
    serve(SAVED)
    renderAssets(`${LIST}/d1`, withAll)
    fireEvent.click(await screen.findByRole('button', { name: 'Edit' }))
    await formReady()
    await waitFor(() => expect(form().getByLabelText(/^Department/)).toHaveValue('WH – Warehouse'))
    expect(form().getByLabelText(/^Department/)).toBeDisabled()
    save()
    await waitFor(() => expect(replaced()).toHaveLength(1))
    expect(replaced()[0][0]).toBe(`${DOCS}/d1`)
    expect(replaced()[0][1]).toEqual({
      org_unit_id: 'u1', reason_text: 'r', event_time: '2026-11-04T10:00:00+05:00',
      lines: [{
        catalog_item_id: 'i1', catalog_uom_id: 'm1', quantity: '5', stock_location_id: 'l1', stock_responsible_id: 'e1', target_kind: 'low_value',
        asset_org_unit_id: 'u2', asset_location_id: 'l1', material_responsible_id: 'e2', actual_user_id: 'e1', inventory_number: 'LV-1', asset_name: 'Chair',
      }],
    })
    expect(created()).toHaveLength(0)
  })
})

describe('T-5640 an older draft with more than 47 lines', () => {
  it('opens with all its lines, counts to 47, refuses Save and lets a line be deleted', async () => {
    const line = (SAVED.lines as Record<string, unknown>[])[0]!
    serve({ ...SAVED, lines: Array.from({ length: 48 }, (_, i) => ({ ...line, line_id: `x${i}`, line_no: i + 1, inventory_number: `LV-${i}` })) })
    renderAssets(`${LIST}/d1`, withAll)
    fireEvent.click(await screen.findByRole('button', { name: 'Edit' }))
    await formReady()
    expect(await screen.findByText('48 of 47 lines')).toBeInTheDocument()
    expect(screen.getByRole('button', { name: 'Add line' })).toBeDisabled()
    save()
    expect(await screen.findByText(assetsMessages.en['assets.doc.error.lines_count'])).toBeInTheDocument()
    expect(replaced()).toHaveLength(0)
    fireEvent.click(screen.getAllByRole('button', { name: /^Delete line/ })[0]!)
    expect(await screen.findByText('47 of 47 lines')).toBeInTheDocument()
  }, 60000)
})

describe('K7 refusal on a line', () => {
  it('inventory_number_taken shows its message on the line (en); the message exists in ru and kk', async () => {
    serve(SAVED)
    clientMock.put.mockRejectedValue(refusal(422, 'inventory_number_taken', { line_no: 1 }))
    renderAssets(`${LIST}/d1`, withAll)
    fireEvent.click(await screen.findByRole('button', { name: 'Edit' }))
    await waitFor(() => expect(form().getByLabelText(/^Department/)).toHaveValue('WH – Warehouse'))
    save()
    const row = await screen.findByTestId('line-editor-row')
    await waitFor(() => expect(row).toHaveClass('is-error'))
    fireEvent.focusIn(within(row).getByLabelText('Asset: inventory number'))
    expect((await screen.findAllByText(/This inventory number is already used\./)).length).toBeGreaterThan(0)
    for (const l of ['en', 'ru', 'kk'] as const) {
      for (const id of ['inventory_number_taken', 'not_linked_stock', 'not_linked_asset', 'lot_required']) {
        expect(assetsMessages[l][`assets.doc.error.${id}`], `${l} ${id}`).toBeTruthy()
      }
    }
  })
})

describe('REQ-761 a fixed asset holds one thing', () => {
  it('a line that becomes a fixed asset turns to 1 and its quantity field is read-only', async () => {
    renderAssets(NEW, withPost)
    await fillHeader()
    const row = await fillLine()
    const kind = within(row).getByLabelText('Asset: kind')
    const qty = (): HTMLInputElement => within(row).getByLabelText('Stock: quantity') as HTMLInputElement
    fireEvent.change(kind, { target: { value: 'fixed' } })
    await waitFor(() => expect(qty().value).toBe('1'))
    expect(qty()).toHaveAttribute('readonly')
    expect(qty().closest('.lf-control')).toHaveClass('lf-control--readonly')
    // back to a low value: the field opens again and keeps 1
    fireEvent.change(kind, { target: { value: 'low_value' } })
    await waitFor(() => expect(qty()).not.toHaveAttribute('readonly'))
    expect(qty().value).toBe('1')
  })
  it('a pasted quantity other than 1 in a fixed line is refused with the text of the check', async () => {
    renderAssets(NEW, withPost)
    await fillHeader()
    const row = await fillLine()
    fireEvent.change(within(row).getByLabelText('Asset: kind'), { target: { value: 'fixed' } })
    const qty = within(row).getByLabelText('Stock: quantity')
    await waitFor(() => expect((qty as HTMLInputElement).value).toBe('1'))
    fireEvent.paste(qty, { clipboardData: { getData: () => '5\t' } })
    await waitFor(() => expect(screen.getByText('The quantity of this asset is 1.')).toBeInTheDocument())
    expect((qty as HTMLInputElement).value).toBe('1')
  })
  it('an old draft with another quantity opens with its value, the field open and the same text at it', async () => {
    serve(assetDoc({
      kind: 'kind_change', location_id: undefined, material_responsible_id: undefined, actual_user_id: undefined,
      lines: [{
        line_id: 'x1', line_no: 1, quantity: '3.000000000', catalog_item_id: 'i1', catalog_uom_id: 'm1', catalog_lot_id: null,
        stock_location_id: 'l1', stock_responsible_id: 'e1', target_kind: 'fixed', asset_org_unit_id: 'u2', asset_location_id: 'l1',
        material_responsible_id: 'e2', actual_user_id: 'e1', inventory_number: 'FA-1', asset_name: 'Chair',
      }],
    }))
    renderAssets(`${LIST}/d1`, withAll)
    fireEvent.click(await screen.findByRole('button', { name: 'Edit' }))
    const row = await screen.findByTestId('line-editor-row')
    const qty = (await within(row).findByLabelText('Stock: quantity')) as HTMLInputElement
    await waitFor(() => expect(qty.value).toBe('3'))
    expect(qty).not.toHaveAttribute('readonly')
    expect((await screen.findAllByText('The quantity of this asset is 1.')).length).toBeGreaterThan(0)
  })
})
