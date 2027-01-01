// @vitest-environment jsdom
/** REQ-970 slice C (BP-ASSETS-10): the record cells of the two line grids (OpeningLinesEditor.tsx and
 *  KindChangeLinesEditor.tsx) are the shared search-and-choose picker; the item and asset cells and the plain lists
 *  of fixed words stay. */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, screen, waitFor, within } from '@testing-library/react'
import { useUiLocaleStore } from '@/i18n/uiLocaleStore'
import { noUuidOnScreen } from '@/test-utils/noUuidInDom'
import { choose, openPicker, pickerInput, shownRows } from './assetsPickerDriver'
import { DOCS, LIST, MASTERS, assetDoc, fakeDocument, fakeMasters, rec, renderAssets, withAll, withPost } from './registerTestKit'

expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid-pickers-c' }, isAuthenticated: true }),
}))
const clientMock = vi.hoisted(() => ({ post: vi.fn(), put: vi.fn(), patch: vi.fn(), get: vi.fn(), delete: vi.fn(), postRaw: vi.fn(), postBlob: vi.fn() }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))

const DATA = {
  ...MASTERS,
  org_unit: [rec('u1', 'org_unit', { code: 'WH', name: 'Warehouse' }), rec('u2', 'org_unit', { code: 'SHELF', name: 'Ёлки team', parent: 'u1' })],
  location_node: [rec('l1', 'location_node', { code: 'R1', name: 'Room 1' }), rec('l2', 'location_node', { code: 'R2', name: 'Room 2' })],
  org_employee: [rec('e1', 'org_employee', { code: 'E-014', full_name: 'Aigul B.' }), rec('e2', 'org_employee', { code: 'E-027', full_name: 'Marat K.' })],
  assets_card: [rec('a1', 'assets_card', { inventory_number: 'FA-0001', name: 'Delivery van', kind: 'fixed' })],
}

beforeEach(() => {
  for (const m of Object.values(clientMock)) m.mockReset()
  window.localStorage.clear()
  fakeMasters(clientMock, DATA)
  clientMock.get.mockResolvedValue({ rows: [], next_cursor: null })
  useUiLocaleStore.getState().setLocaleTransient('en')
})
afterEach(() => cleanup())

const OPENING_CELLS = ['location', 'responsible', 'user'] as const
const KC_CELLS = ['stockLocation', 'stockResponsible', 'assetOrgUnit', 'assetLocation', 'materialResponsible', 'actualUser'] as const
const op = (f: string) => `asset-opening-${f}-ln-0-${f}`
const kc = (f: string) => `asset-kc-${f}-ln-0-${f}`
const PEOPLE = ['Aigul B.–E-014', 'Marat K.–E-027']
const PLACES = ['Room 1–R1', 'Room 2–R2']

async function addLine(kind: 'opening' | 'kind_change') {
  const view = renderAssets(`${LIST}/new?kind=${kind}`, withPost)
  fireEvent.click(await screen.findByRole('button', { name: 'Add line' }))
  await screen.findAllByTestId('line-editor-row')
  return view
}

async function rowsOf(testId: string, expected: readonly string[]) {
  await openPicker(testId)
  await waitFor(() => expect(shownRows(testId)).toEqual(expected))
}

describe('the opening grid', () => {
  it('shows name first, None only on the optional cells, no cross on the required one', async () => {
    const view = await addLine('opening')
    // the person cells carry the person placeholder; the empty choice covers it in grey once the list is open
    for (const f of OPENING_CELLS.slice(1)) expect(pickerInput(op(f)).placeholder).toBe('Search by name or personnel number')
    await rowsOf(op('location'), ['None', ...PLACES])
    await rowsOf(op('responsible'), PEOPLE)
    await rowsOf(op('user'), ['None', ...PEOPLE])
    await choose(op('location'), 'l2')
    await choose(op('responsible'), 'e1')
    await choose(op('user'), 'e2')
    expect(pickerInput(op('location')).value).toBe('Room 2 – R2')
    expect(pickerInput(op('responsible')).value).toBe('Aigul B. – E-014')
    expect(screen.queryByTestId(`${op('responsible')}-clear`)).toBeNull()
    fireEvent.click(screen.getByTestId(`${op('user')}-clear`))
    expect(pickerInput(op('user')).value).toBe('None')
    // the asset cell keeps the item picker of the scanner
    expect(screen.getByLabelText('Asset card').closest('.lf-refpicker')).toBeNull()
    expect(noUuidOnScreen(view.container)).toBe(true)
  })

  it('narrows by code and by name, and the keyboard opens, picks and closes', async () => {
    await addLine('opening')
    await rowsOf(op('responsible'), PEOPLE)
    const input = pickerInput(op('responsible'))
    fireEvent.change(input, { target: { value: 'e-027' } })
    expect(shownRows(op('responsible'))).toEqual(['Marat K.–E-027'])
    fireEvent.keyDown(input, { key: 'Enter' })
    expect(input.value).toBe('Marat K. – E-027')
    fireEvent.keyDown(input, { key: 'ArrowDown' })
    expect(shownRows(op('responsible'))).toEqual(PEOPLE)
    fireEvent.keyDown(input, { key: 'Escape' })
    expect(screen.queryByTestId(`${op('responsible')}-list`)).toBeNull()
  })

  it('says so when the term matches nothing', async () => {
    await addLine('opening')
    await rowsOf(op('location'), ['None', ...PLACES])
    fireEvent.change(pickerInput(op('location')), { target: { value: 'zzz' } })
    expect(screen.getByTestId(`${op('location')}-no-match`)).toBeInTheDocument()
  })
})

describe('the change-of-kind grid', () => {
  it('shows the six cells by their display, with the empty choices of the screen; fixed words stay plain lists', async () => {
    const view = await addLine('kind_change')
    // the person cells carry the person placeholder; the empty choice covers it in grey once the list is open
    for (const f of ['stockResponsible', 'materialResponsible', 'actualUser']) {
      expect(pickerInput(kc(f)).placeholder).toBe('Search by name or personnel number')
    }
    await rowsOf(kc('stockLocation'), PLACES)
    await rowsOf(kc('stockResponsible'), PEOPLE)
    await rowsOf(kc('assetOrgUnit'), ['Same as the document', 'WH–Warehouse', 'SHELF–Ёлки team'])
    await rowsOf(kc('assetLocation'), PLACES)
    await rowsOf(kc('materialResponsible'), PEOPLE)
    await rowsOf(kc('actualUser'), ['None', ...PEOPLE])
    // a unit in a tree shows its parents in a second line, not a path in its name
    expect(screen.getByTestId(`${kc('assetOrgUnit')}-option-u2`)).toHaveTextContent('Warehouse')
    await choose(kc('assetOrgUnit'), 'u2')
    expect(pickerInput(kc('assetOrgUnit')).value).toBe('SHELF – Ёлки team')
    fireEvent.click(screen.getByTestId(`${kc('assetOrgUnit')}-clear`))
    expect(pickerInput(kc('assetOrgUnit')).value).toBe('Same as the document')
    const row = screen.getAllByTestId('line-editor-row')[0]!
    expect(row.querySelectorAll('.lf-refpicker')).toHaveLength(KC_CELLS.length)
    expect(within(row).getByLabelText('Asset: kind').tagName).toBe('SELECT')
    expect(noUuidOnScreen(view.container)).toBe(true)
  })

  it('keeps a stored value that the list does not hold visible by its name, never by its id', async () => {
    const SAVED = assetDoc({
      kind: 'kind_change', location_id: undefined, material_responsible_id: undefined, actual_user_id: undefined, reason_text: 'r', note: null,
      lines: [{
        line_id: 'x1', line_no: 1, quantity: '5.000000000', catalog_item_id: 'i1', catalog_uom_id: 'm1', catalog_lot_id: null, stock_location_id: 'l9',
        stock_responsible_id: 'e9', target_kind: 'low_value', asset_org_unit_id: 'u9', asset_location_id: 'l1', material_responsible_id: 'e9',
        actual_user_id: null, inventory_number: 'LV-1', asset_name: 'Chair',
      }],
    })
    const gone: Record<string, ReturnType<typeof rec>> = {
      l9: rec('l9', 'location_node', { code: 'OLD-R', name: 'Old room', active: false }),
      e9: rec('e9', 'org_employee', { code: 'E-001', full_name: 'Dana O.', active: false }),
      u9: rec('u9', 'org_unit', { code: 'OLD', name: 'Closed department', active: false }),
    }
    const masters = clientMock.post.getMockImplementation()!
    clientMock.post.mockImplementation(async (p: string, b: { filters?: { field: string; value?: string[] }[] }) => {
      const filters = b?.filters ?? []
      if (p !== DOCS && filters.length === 1 && filters[0]!.field === 'record_id') {
        const found = (filters[0]!.value ?? []).flatMap((x) => (gone[x] ? [gone[x]] : []))
        if (found.length > 0) return { items: found, next_cursor: null }
      }
      return masters(p, b)
    })
    fakeDocument(clientMock, SAVED)
    const view = renderAssets(`${LIST}/d1`, withAll)
    fireEvent.click(await screen.findByRole('button', { name: 'Edit' }))
    await waitFor(() => expect(pickerInput(kc('stockLocation')).value).toBe('Old room – OLD-R'))
    await waitFor(() => expect(pickerInput(kc('stockResponsible')).value).toBe('Dana O. – E-001'))
    expect(pickerInput(kc('materialResponsible')).value).toBe('Dana O. – E-001')
    await waitFor(() => expect(pickerInput(kc('assetOrgUnit')).value).toBe('OLD – Closed department'))
    expect(noUuidOnScreen(view.container)).toBe(true)
  })
})
