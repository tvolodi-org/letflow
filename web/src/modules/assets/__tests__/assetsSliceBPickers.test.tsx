// @vitest-environment jsdom
/** REQ-970 slice B (BP-ASSETS-10): the fields of a side of an asset document (AssetSideGroup.tsx, drawn by
 *  DocumentForm.tsx) and the department filter of the document list (DocumentList.tsx) are the shared
 *  search-and-choose picker, with the name and the code apart. */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, screen, waitFor } from '@testing-library/react'
import { useUiLocaleStore } from '@/i18n/uiLocaleStore'
import { noUuidOnScreen } from '@/test-utils/noUuidInDom'
import { choose, openPicker, pickerInput, shownRows } from './assetsPickerDriver'
import { DOCS, LIST, assetDoc, fakeDocument, fakeMasters, rec, renderAssets, routeCalls, withAll, withPost } from './registerTestKit'

expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid-pickers-b' }, isAuthenticated: true }),
}))
const clientMock = vi.hoisted(() => ({ post: vi.fn(), put: vi.fn(), patch: vi.fn(), get: vi.fn(), delete: vi.fn() }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))

const NEW = `${LIST}/new?kind=handover`
const DATA = {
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

const id = (field: string, side: 'from' | 'to' = 'from') => `asset-doc-${side}-${field}`
const FILTER = 'asset-documents-filter-org-unit'

async function ready(testId: string, rows: number) {
  await openPicker(testId)
  await waitFor(() => expect(shownRows(testId)).toHaveLength(rows))
}

describe('a side of a document', () => {
  it('shows the department code first and the place and persons name first; None is the empty choice of the optional ones', async () => {
    const view = renderAssets(NEW, withPost)
    await screen.findByTestId('side-to')
    for (const side of ['from', 'to'] as const) {
      for (const [field, rows] of [
        ['orgUnitId', ['WH–Warehouse', 'SHELF–Ёлки team']],
        ['locationId', ['None', 'Room 1–R1']],
        ['responsibleId', ['Aigul B.–E-014', 'Marat K.–E-027']],
        ['userId', ['None', 'Aigul B.–E-014', 'Marat K.–E-027']],
      ] as const) {
        await ready(id(field, side), rows.length)
        expect(shownRows(id(field, side)), `${side} ${field}`).toEqual(rows)
      }
    }
    expect(noUuidOnScreen(view.container)).toBe(true)
  })

  it('narrows by code and by name (ё as е), shows the parents of a unit, and asks the person by name or number', async () => {
    renderAssets(NEW, withPost)
    await ready(id('orgUnitId'), 2)
    fireEvent.change(pickerInput(id('orgUnitId')), { target: { value: '  елки ' } })
    expect(shownRows(id('orgUnitId'))).toEqual(['SHELF–Ёлки team'])
    expect(screen.getByTestId(`${id('orgUnitId')}-option-u2`)).toHaveTextContent('Warehouse')
    await ready(id('responsibleId'), 2)
    fireEvent.change(pickerInput(id('responsibleId')), { target: { value: 'e-027' } })
    expect(shownRows(id('responsibleId'))).toEqual(['Marat K.–E-027'])
    expect(pickerInput(id('responsibleId')).placeholder).toBe('Search by name or personnel number')
    expect(pickerInput(id('userId')).placeholder).toBe('Search by name or personnel number')
  })

  it('has no cross on the required department and responsible; the cross of an optional field selects None', async () => {
    renderAssets(NEW, withPost)
    await screen.findByTestId('side-to')
    await choose(id('orgUnitId'), 'u1')
    await choose(id('responsibleId'), 'e1')
    await choose(id('userId'), 'e2')
    expect(pickerInput(id('orgUnitId')).value).toBe('WH – Warehouse')
    expect(pickerInput(id('responsibleId')).value).toBe('Aigul B. – E-014')
    expect(screen.queryByTestId(`${id('orgUnitId')}-clear`)).toBeNull()
    expect(screen.queryByTestId(`${id('responsibleId')}-clear`)).toBeNull()
    fireEvent.click(screen.getByTestId(`${id('userId')}-clear`))
    expect(pickerInput(id('userId')).value).toBe('None')
  })

  it('keeps the keyboard of the shared picker: ArrowDown opens, Enter picks, Escape closes, Tab leaves', async () => {
    renderAssets(NEW, withPost)
    await ready(id('locationId'), 2)
    const input = pickerInput(id('locationId'))
    fireEvent.keyDown(input, { key: 'Escape' })
    expect(input).toHaveAttribute('aria-expanded', 'false')
    fireEvent.keyDown(input, { key: 'ArrowDown' })
    fireEvent.change(input, { target: { value: 'R1' } })
    fireEvent.keyDown(input, { key: 'Enter' })
    expect(input.value).toBe('Room 1 – R1')
    fireEvent.keyDown(input, { key: 'ArrowDown' })
    fireEvent.keyDown(input, { key: 'Tab' })
    expect(input).toHaveAttribute('aria-expanded', 'false')
    fireEvent.blur(input)
    expect(input.value).toBe('Room 1 – R1')
  })

  it('says that a list with nothing to choose holds nothing', async () => {
    fakeMasters(clientMock, { ...DATA, location_node: [] })
    renderAssets(NEW, withPost)
    await screen.findByTestId('side-to')
    await openPicker(id('locationId'))
    expect(await screen.findByTestId(`${id('locationId')}-empty`)).toHaveTextContent('There is nothing to choose yet.')
  })

  it('keeps the retired department, place and persons of a draft visible by name', async () => {
    const draft = assetDoc({ org_unit_id: 'u9', location_id: 'l9', material_responsible_id: 'e9', actual_user_id: 'e8' })
    const old = [
      rec('u9', 'org_unit', { code: 'OLD', name: 'Closed unit', active: false }),
      rec('l9', 'location_node', { code: 'R9', name: 'Old room', active: false }),
      rec('e9', 'org_employee', { full_name: 'Gone Person', active: false }),
      rec('e8', 'org_employee', { full_name: 'Left User', active: false }),
    ]
    const masters = clientMock.post.getMockImplementation()!
    clientMock.post.mockImplementation(async (path: string, body: { filters?: { field: string; value?: string[] }[] }) => {
      const only = body?.filters?.length === 1 && body.filters[0]!.field === 'record_id' ? body.filters[0]!.value : undefined
      const found = old.filter((r) => only?.includes(r.record_id))
      return found.length > 0 ? { items: found, next_cursor: null } : masters(path, body)
    })
    fakeDocument(clientMock, draft)
    const view = renderAssets(`${LIST}/d1`, withAll)
    fireEvent.click(await screen.findByRole('button', { name: 'Edit' }))
    for (const [field, text] of [
      ['orgUnitId', 'OLD – Closed unit'],
      ['locationId', 'Old room – R9'],
      ['responsibleId', 'Gone Person'],
      ['userId', 'Left User'],
    ] as const) {
      await waitFor(() => expect(pickerInput(id(field)).value, field).toBe(text))
    }
    expect(noUuidOnScreen(view.container)).toBe(true)
  })

  it('carries the person placeholder and None in Russian and Kazakh', async () => {
    for (const [locale, person] of [['ru', 'Поиск по имени или табельному номеру'], ['kk', 'Аты немесе табель нөмірі бойынша іздеу']] as const) {
      useUiLocaleStore.getState().setLocaleTransient(locale)
      renderAssets(NEW, withPost)
      await screen.findByTestId('side-to')
      expect(pickerInput(id('responsibleId')).placeholder).toBe(person)
      await openPicker(id('userId'))
      expect(shownRows(id('userId'))[0]).toBe(locale === 'ru' ? 'Нет' : 'Жоқ')
      cleanup()
    }
  })
})

describe('the department filter of the document list', () => {
  it('is CODE - Name after All, sends the id and All empties it', async () => {
    renderAssets(LIST, withPost)
    await ready(FILTER, 3)
    expect(shownRows(FILTER)).toEqual(['All', 'WH–Warehouse', 'SHELF–Ёлки team'])
    fireEvent.change(pickerInput(FILTER), { target: { value: 'shelf' } })
    fireEvent.keyDown(pickerInput(FILTER), { key: 'Enter' })
    expect(pickerInput(FILTER).value).toBe('SHELF – Ёлки team')
    await waitFor(() => expect(routeCalls(clientMock, 'documents').at(-1)).toEqual({ org_unit_id: 'u2' }))
    await choose(FILTER, '')
    expect(pickerInput(FILTER).value).toBe('All')
    // the unfiltered list is served from the cache; no request ever carries an empty department
    expect(clientMock.get.mock.calls.filter(([p]) => p === DOCS).map(([, q]) => q)).not.toContainEqual({ org_unit_id: '' })
  })
})
