// @vitest-environment jsdom
/**
 * REQ-970 slice E (BP-PROCUREMENT-15): the department and the unit of measure of the purchase request form are
 * the shared search-and-choose picker (web/src/components/ui/RefPicker.tsx): the name and the code of the record
 * apart, the search of the name and of the code in the field itself, the parents of a unit in a tree on the second
 * line of the list, never an id. The priority and the kind of a line keep the plain list: they hold a fixed word.
 */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react'
import { MemoryRouter, useRoutes } from 'react-router-dom'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import { ToastContainer } from '@/components/ui/Toast'
import { GLOSSARY } from '@/i18n/glossary'
import { useUiLocaleStore } from '@/i18n/uiLocaleStore'
import { noUuidOnScreen } from '@/test-utils/noUuidInDom'
import { procurementRouteObjects } from '../procurementRoutes'
import { choose, openPicker, pickerInput, shownRows } from './procurementPickerDriver'

expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid-pickers-e' }, isAuthenticated: true }),
}))
const client = vi.hoisted(() => ({ get: vi.fn(), post: vi.fn() }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client }))

const API = '/api/v1/modules/procurement/purchase-requests'
const ENTITIES = '/api/v1/entities/query'
/** Two org units: the second one is a child of the first (a tree). */
const UNITS = [
  { record_id: 'd-1', entity_type: 'org_unit', deleted: false, field_values: { code: 'WH', name: 'Warehouse' } },
  { record_id: 'd-2', entity_type: 'org_unit', deleted: false, field_values: { code: 'SHELF', name: 'Ёлки team', parent: 'd-1' } },
]
/** One unit of measure with a name and one without: the second shows its code alone. */
const MEASURES = [
  { record_id: 'u-1', entity_type: 'catalog_uom', deleted: false, field_values: { code: 'pcs', name: 'pieces' } },
  { record_id: 'u-2', entity_type: 'catalog_uom', deleted: false, field_values: { code: 'kg' } },
]
const DEPARTMENT = 'pr-department_id'
const UNIT = 'pr-line-0-unit_id'

function Routes() {
  return useRoutes(procurementRouteObjects)
}
function renderForm() {
  const qc = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  const state = { status: 'ready' as const, info: { roles: [], platform_tenant: false, permissions: ['ProcurementRequestWrite', 'ProcurementRequestRead'] } }
  return render(
    <QueryClientProvider client={qc}>
      <AccessStateProvider state={state}>
        <MemoryRouter initialEntries={['/admin/procurement/requests/new']}><Routes /></MemoryRouter>
      </AccessStateProvider>
      <ToastContainer />
    </QueryClientProvider>,
  )
}
async function ready(testId: string, rows: number) {
  await openPicker(testId)
  await waitFor(() => expect(shownRows(testId)).toHaveLength(rows))
}

beforeEach(() => {
  for (const m of Object.values(client)) m.mockReset()
  client.get.mockImplementation(async (path: string) => (path === API ? { items: [], next_cursor: null } : { document_id: 'doc-1', current_version_no: 1, content_hash: null, state: 'draft', approved: false, decisions: [], fulfilment_status: null }))
  client.post.mockImplementation(async (path: string, body: unknown) => {
    if (path === ENTITIES) {
      const type = (body as { entity_type?: string }).entity_type
      return { items: type === 'org_unit' ? UNITS : MEASURES, next_cursor: null }
    }
    if (path === API) return { document_id: 'doc-1', version_no: 1, status: 'draft', content: { total: '0', lines: [] } }
    throw new Error(`unexpected call ${path}`)
  })
  useUiLocaleStore.getState().setLocaleTransient('en')
})
afterEach(cleanup)

describe('the pickers of the purchase request form', () => {
  it('shows the department code first and the unit of measure name first, the code alone when the record has no name', async () => {
    const view = renderForm()
    await ready(DEPARTMENT, 2)
    expect(shownRows(DEPARTMENT)).toEqual(['WH–Warehouse', 'SHELF–Ёлки team'])
    await ready(UNIT, 2)
    expect(shownRows(UNIT)).toEqual(['pieces–pcs', 'kg'])
    // the field shows the value in the display of its kind
    await choose(DEPARTMENT, 'd-1')
    expect(pickerInput(DEPARTMENT).value).toBe('WH – Warehouse')
    await choose(UNIT, 'u-1')
    expect(pickerInput(UNIT).value).toBe('pieces – pcs')
    expect(noUuidOnScreen(view.container)).toBe(true)
  })

  it('shows the parents of a unit in a tree on the second line of the list', async () => {
    renderForm()
    await ready(DEPARTMENT, 2)
    expect(screen.getByTestId(`${DEPARTMENT}-option-d-2`)).toHaveTextContent('Warehouse')
    // the field shows only the chosen record: never its path
    await choose(DEPARTMENT, 'd-2')
    expect(pickerInput(DEPARTMENT).value).toBe('SHELF – Ёлки team')
  })

  it('narrows by code and by name (the case and the spaces ignored, ё as е)', async () => {
    renderForm()
    await ready(DEPARTMENT, 2)
    fireEvent.change(pickerInput(DEPARTMENT), { target: { value: '  елки ' } })
    expect(shownRows(DEPARTMENT)).toEqual(['SHELF–Ёлки team'])
    await ready(UNIT, 2)
    fireEvent.change(pickerInput(UNIT), { target: { value: 'PCS' } })
    expect(shownRows(UNIT)).toEqual(['pieces–pcs'])
  })

  it('keeps the keyboard of the shared picker: ArrowDown opens, Enter picks, Escape closes, Tab leaves', async () => {
    renderForm()
    const input = await openPicker(DEPARTMENT)
    expect(shownRows(DEPARTMENT)).toHaveLength(2)
    fireEvent.keyDown(input, { key: 'ArrowDown' })
    fireEvent.keyDown(input, { key: 'Enter' })
    await waitFor(() => expect(pickerInput(DEPARTMENT).value).toBe('WH – Warehouse'))
    fireEvent.keyDown(input, { key: 'Escape' })
    fireEvent.keyDown(input, { key: 'Escape' })
    fireEvent.keyDown(input, { key: 'Tab' })
    expect(pickerInput(DEPARTMENT).value).toBe('WH – Warehouse')
  })

  it('has no empty choice and no cross: the server refuses a request without a department and a line without a unit', async () => {
    renderForm()
    await ready(DEPARTMENT, 2)
    expect(shownRows(DEPARTMENT).some((r) => r.trim() === '')).toBe(false)
    await choose(DEPARTMENT, 'd-1')
    expect(screen.queryByTestId(`${DEPARTMENT}-clear`)).toBeNull()
    expect(pickerInput(DEPARTMENT)).toHaveAttribute('aria-required', 'true')
  })

  it('sends the id of the record the person chose', async () => {
    renderForm()
    await choose(DEPARTMENT, 'd-1')
    await choose(UNIT, 'u-1')
    fireEvent.change(screen.getByLabelText('Description'), { target: { value: 'A4 paper' } })
    fireEvent.click(screen.getByRole('button', { name: 'Save the draft' }))
    await waitFor(() => expect(client.post.mock.calls.some((c) => c[0] === API)).toBe(true))
    const body = client.post.mock.calls.find((c) => c[0] === API)![1] as { department_id: string; lines: { unit_id: string }[] }
    expect(body.department_id).toBe('d-1')
    expect(body.lines[0].unit_id).toBe('u-1')
  })

  it('says "Choose" in the empty field of a unit (a short list) and keeps the hint of the search in the department', async () => {
    renderForm()
    await ready(DEPARTMENT, 2)
    // the department has a long list: its field says what the search looks for
    expect(pickerInput(DEPARTMENT)).toHaveAttribute('placeholder', 'Search by name or code')
    await ready(UNIT, 2)
    // the unit is chosen from a short list: its narrow field says only that one chooses
    expect(pickerInput(UNIT)).toHaveAttribute('placeholder', 'Choose')
  })

  it('hangs the class the shared style of the form needs (the width on a phone and the gap of the sections)', async () => {
    const view = renderForm()
    await ready(DEPARTMENT, 2)
    expect(view.container.querySelector('form.lf-procurement')).not.toBeNull()
  })

  it('says that the list was cut when the loader reached the cap', async () => {
    let page = 0
    client.post.mockImplementation(async (path: string, body: unknown) => {
      if (path === ENTITIES) {
        const type = (body as { entity_type?: string }).entity_type
        const items = type === 'org_unit' ? UNITS : MEASURES
        // the loader asks for the next page and the server always has one: the list is cut at the cap
        return { items, next_cursor: `more${(page += 1)}` }
      }
      throw new Error(`unexpected call ${path}`)
    })
    renderForm()
    expect(await screen.findByTestId('list-truncated')).toBeInTheDocument()
  })

  it('names the department with the one word of the glossary in the notice of a cut list', async () => {
    // the notice of a cut list names the department: the one word of the glossary, never a retired one (T-5127)
    for (const loc of ['ru', 'kk'] as const) {
      useUiLocaleStore.getState().setLocaleTransient(loc)
      let page = 0
      client.post.mockImplementation(async (path: string, body: unknown) => {
        if (path === ENTITIES) {
          const type = (body as { entity_type?: string }).entity_type
          const items = type === 'org_unit' ? UNITS : MEASURES
          // the loader asks for the next page and the server always has one: the list is cut at the cap
          return { items, next_cursor: `more${(page += 1)}` }
        }
        throw new Error(`unexpected call ${path}`)
      })
      renderForm()
      const notice = (await screen.findByTestId('list-truncated')).textContent ?? ''
      expect(notice.toLowerCase()).toContain(GLOSSARY['org.unit'][loc])
      expect(notice).not.toMatch(/Отдел|бөлім(?!ше)/)
      cleanup()
    }
  })
})
