// @vitest-environment jsdom
/** REQ-970 slice A (BP-ASSETS-01, -11, -13): the card list filter (AssetCardsPage.tsx), the six balance filters
 *  (BalancesPage.tsx) and the department and chair of the count order (AssetCountOrderForm.tsx) are the shared
 *  search-and-choose picker, with the name and the code apart (assetsPickers.ts). */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, screen, waitFor, within } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import { useUiLocaleStore } from '@/i18n/uiLocaleStore'
import { noUuidOnScreen } from '@/test-utils/noUuidInDom'
import { COUNT_MASTERS, FULL, LIST, accessOf, fakeCounts, order, renderAssets } from './assetCountsTestKit'
import { choose, openPicker, pickerInput, shownRows } from './assetsPickerDriver'
import { fakeMasters, rec, withRead } from './registerTestKit'
import { refOptions, refText } from '../assetsPickers'

expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid-pickers' }, isAuthenticated: true }),
}))
const clientMock = vi.hoisted(() => ({ post: vi.fn(), put: vi.fn(), patch: vi.fn(), get: vi.fn(), delete: vi.fn() }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))

const BAL = '/admin/assets/balances'
const CARDS = '/admin/assets/cards'
const DATA = {
  assets_card: [rec('a1', 'assets_card', { inventory_number: 'FA-0001', name: 'Delivery van' }), rec('a2', 'assets_card', { inventory_number: 'FA-0002', name: 'Laptop' })],
  org_unit: [rec('u1', 'org_unit', { code: 'WH', name: 'Warehouse' }), rec('u2', 'org_unit', { code: 'SHELF', name: 'Ёлки team', parent: 'u1' })],
  location_node: [rec('l1', 'location_node', { code: 'R1', name: 'Room 1' })],
  org_employee: [rec('e1', 'org_employee', { code: 'E-014', full_name: 'Aigul B.' }), rec('e2', 'org_employee', { code: 'E-027', full_name: 'Marat K.' })],
}

beforeEach(() => {
  for (const m of Object.values(clientMock)) m.mockReset()
  fakeMasters(clientMock, DATA)
  clientMock.get.mockResolvedValue({ rows: [], next_cursor: null })
  useUiLocaleStore.getState().setLocaleTransient('en')
})
afterEach(() => cleanup())

const filterCalls = () => clientMock.get.mock.calls.filter(([p]) => String(p).endsWith('/balances')).map(([, q]) => q ?? {})
const id = (key: string) => `asset-balance-${key}`

async function ready(testId: string, rows: number) {
  await openPicker(testId)
  await waitFor(() => expect(shownRows(testId)).toHaveLength(rows))
}

describe('the option shape', () => {
  const o = { value: 'x', label: 'WH - Warehouse', name: 'Warehouse', code: 'WH' }
  it('carries the name and the code apart, and the chip reads like the field', () => {
    expect(refOptions([o])).toEqual([{ value: 'x', name: 'Warehouse', code: 'WH', parents: undefined }])
    expect(refText(o, 'codeName')).toBe('WH – Warehouse')
    expect(refText(o, 'name')).toBe('Warehouse – WH')
    expect(refText({ value: 'x', label: 'pcs', name: '', code: 'pcs' }, 'name')).toBe('pcs')
  })
})

describe('the balance filters', () => {
  it('show the asset and the department code first, the place and the person name first, and All as the empty choice', async () => {
    const view = renderAssets(BAL, withRead)
    await ready(id('asset'), 3)
    expect(shownRows(id('asset'))).toEqual(['All', 'FA-0001–Delivery van', 'FA-0002–Laptop'])
    for (const [key, rows] of [
      ['org_unit', ['All', 'WH–Warehouse', 'SHELF–Ёлки team']],
      ['scope_subtree', ['All', 'WH–Warehouse', 'SHELF–Ёлки team']],
      ['location', ['All', 'Room 1–R1']],
      ['material_responsible', ['All', 'Aigul B.–E-014', 'Marat K.–E-027']],
      ['actual_user', ['All', 'Aigul B.–E-014', 'Marat K.–E-027']],
    ] as const) {
      await openPicker(id(key))
      expect(shownRows(id(key)), key).toEqual(rows)
    }
    expect(noUuidOnScreen(view.container)).toBe(true)
  })

  it('narrows by code and by name (spaces and case ignored, ё as е) and shows the parents of a unit', async () => {
    renderAssets(BAL, withRead)
    await ready(id('org_unit'), 3)
    const input = pickerInput(id('org_unit'))
    fireEvent.change(input, { target: { value: '  елки ' } })
    expect(shownRows(id('org_unit'))).toContain('SHELF–Ёлки team')
    expect(shownRows(id('org_unit'))).not.toContain('WH–Warehouse')
    expect(screen.getByTestId(`${id('org_unit')}-option-u2`)).toHaveTextContent('Warehouse')
    fireEvent.change(input, { target: { value: 'wh' } })
    expect(shownRows(id('org_unit'))).toContain('WH–Warehouse')
    expect(filterCalls()).toEqual([{}])
  })

  it('sends the id, names the chip like the field, and All empties the filter', async () => {
    renderAssets(BAL, withRead)
    await ready(id('asset'), 3)
    await choose(id('asset'), 'a1')
    expect(pickerInput(id('asset')).value).toBe('FA-0001 – Delivery van')
    await waitFor(() => expect(filterCalls().at(-1)).toEqual({ asset: 'a1' }))
    expect(screen.getByTestId('filter-bar-chip')).toHaveTextContent('Asset: FA-0001 – Delivery van')
    await choose(id('asset'), '')
    expect(pickerInput(id('asset')).value).toBe('All')
    await waitFor(() => expect(screen.queryByTestId('filter-bar-chip')).not.toBeInTheDocument())
  })

  it('keeps the keyboard of the shared picker: ArrowDown opens, Enter picks, Escape closes then clears, Tab leaves', async () => {
    renderAssets(BAL, withRead)
    await ready(id('location'), 2)
    const input = pickerInput(id('location'))
    fireEvent.keyDown(input, { key: 'Escape' })
    expect(input).toHaveAttribute('aria-expanded', 'false')
    fireEvent.keyDown(input, { key: 'ArrowDown' })
    expect(input).toHaveAttribute('aria-expanded', 'true')
    fireEvent.change(input, { target: { value: 'R1' } })
    fireEvent.keyDown(input, { key: 'Enter' })
    expect(input.value).toBe('Room 1 – R1')
    fireEvent.keyDown(input, { key: 'ArrowDown' })
    fireEvent.change(input, { target: { value: 'zzz' } })
    fireEvent.keyDown(input, { key: 'Escape' })
    fireEvent.keyDown(input, { key: 'Escape' })
    expect(input.value).toBe('Room 1 – R1')
    fireEvent.keyDown(input, { key: 'ArrowDown' })
    fireEvent.keyDown(input, { key: 'Tab' })
    expect(input).toHaveAttribute('aria-expanded', 'false')
  })

  it('says that a list with nothing to choose holds nothing', async () => {
    fakeMasters(clientMock, { ...DATA, location_node: [] })
    renderAssets(BAL, withRead)
    await openPicker(id('location'))
    expect(shownRows(id('location'))).toEqual(['All'])
    expect(await screen.findByTestId(`${id('location')}-empty`)).toHaveTextContent('There is nothing to choose yet.')
  })
})

describe('the card list filter', () => {
  it('shows the department CODE - Name after All departments', async () => {
    renderAssets(CARDS, accessOf('AssetsRead', 'AssetsCardWrite'))
    await ready('asset-filter-org-unit', 3)
    expect(shownRows('asset-filter-org-unit')).toEqual(['All departments', 'WH–Warehouse', 'SHELF–Ёлки team'])
  })
})

describe('the count order', () => {
  async function openForm() {
    await userEvent.click(await screen.findByTestId('count-new'))
    return screen.findByTestId('count-order-form')
  }

  it('offers no empty choice and no cross on the required department and chair; the chair is name first', async () => {
    fakeCounts(clientMock)
    renderAssets(LIST, FULL)
    await openForm()
    await choose('asset-count-field-org-unit', 'u1')
    expect(pickerInput('asset-count-field-org-unit').value).toBe('WH – Warehouse')
    expect(screen.queryByTestId('asset-count-field-org-unit-clear')).not.toBeInTheDocument()
    await openPicker('asset-count-field-chair')
    expect(shownRows('asset-count-field-chair')).toEqual(COUNT_MASTERS.org_employee.map((e) => e.field_values['full_name']))
  })

  it('keeps a retired department and chair of a draft visible by name', async () => {
    fakeCounts(clientMock, { orders: [order({ org_unit_id: 'u9', chair_employee_id: 'e9' })] })
    const masters = clientMock.post.getMockImplementation() as (p: string, b?: unknown) => Promise<unknown>
    clientMock.post.mockImplementation(async (path: string, body: { entity_type: string; filters?: { field: string }[] }) => {
      const byId = body?.filters?.length === 1 && body.filters[0]!.field === 'record_id'
      if (path === '/api/v1/entities/query' && byId) {
        const old = {
          org_unit: rec('u9', 'org_unit', { code: 'OLD', name: 'Closed unit', active: false }),
          org_employee: rec('e9', 'org_employee', { full_name: 'Gone Person', active: false }),
        }[body.entity_type as 'org_unit' | 'org_employee']
        if (old) return { items: [old], next_cursor: null }
      }
      return masters(path, body)
    })
    renderAssets(`${LIST}/c1`, FULL)
    await userEvent.click(await screen.findByTestId('count-edit'))
    const form = await screen.findByTestId('count-order-form')
    await waitFor(() => expect((within(form).getByTestId('asset-count-field-org-unit-input') as HTMLInputElement).value).toBe('OLD – Closed unit'))
    await waitFor(() => expect((within(form).getByTestId('asset-count-field-chair-input') as HTMLInputElement).value).toBe('Gone Person'))
  })
})
