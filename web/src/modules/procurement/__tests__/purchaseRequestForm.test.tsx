// @vitest-environment jsdom
/** BP-PROCUREMENT-15: the form a requester raises a purchase request with, and the submit of the draft. */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, render, screen } from '@testing-library/react'
import { MemoryRouter, useRoutes } from 'react-router-dom'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import { ToastContainer } from '@/components/ui/Toast'
import { procurementRouteObjects } from '../procurementRoutes'
import { choose } from './procurementPickerDriver'

expect.extend(jestDomMatchers)
vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid-p' }, isAuthenticated: true }),
}))
const client = vi.hoisted(() => ({ get: vi.fn(), post: vi.fn() }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client }))

const API = '/api/v1/modules/procurement/purchase-requests'
const ENTITIES = '/api/v1/entities/query'
const DEPT = { record_id: 'd-1', entity_type: 'org_unit', deleted: false, field_values: { code: 'WH', name: 'Warehouse' } }
const UNIT = { record_id: 'u-1', entity_type: 'catalog_uom', deleted: false, field_values: { code: 'pcs' } }
const DETAIL = { document_id: 'doc-1', current_version_no: 1, content_hash: null, state: 'draft', approved: false, decisions: [], fulfilment_status: null }
/** The answer of the raise: the server calculated the totals of the line and of the request (exact decimals, normalized:
 *  10 x 3.50 is "35", never "35.00"). */
const DRAFT = { document_id: 'doc-1', version_no: 1, status: 'draft', content: { total: '35', lines: [{ line_total: '35' }] } }
const ISSUED = { document_id: 'doc-1', version_no: 1, content_hash: null, number: 'PR-1', state: 'submitted' }
/**
 * The fields the form is filled with: one material line. The department and the unit of measure are RECORDS:
 * they are chosen from the list of the shared picker (REQ-970 slice E), the other fields are typed.
 */
const FILL = [['Justification', 'Paper for the office'], ['Required date', '2026-12-31'], ['Description', 'A4 paper'], ['Quantity', '10'], ['Estimated unit cost', '3.50']]
/** The test id of the picker of the department (the header of the form). */
const DEPARTMENT = 'pr-department_id'
/** The test id of the picker of the unit of measure of the first line. */
const UNIT_PICKER = 'pr-line-0-unit_id'

function Routes() {
  return useRoutes(procurementRouteObjects)
}
function renderAt(permissions = ['ProcurementRequestWrite', 'ProcurementRequestRead']) {
  const qc = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  const state = { status: 'ready' as const, info: { roles: [], platform_tenant: false, permissions } }
  return render(
    <QueryClientProvider client={qc}>
      <AccessStateProvider state={state}>
        <MemoryRouter initialEntries={['/admin/procurement/requests/new']}><Routes /></MemoryRouter>
      </AccessStateProvider>
      <ToastContainer />
    </QueryClientProvider>,
  )
}
async function fill() {
  await screen.findByTestId(`${DEPARTMENT}-input`)
  await choose(DEPARTMENT, 'd-1')
  await choose(UNIT_PICKER, 'u-1')
  for (const [label, value] of FILL) fireEvent.change(screen.getByLabelText(label), { target: { value } })
}
const callsTo = (path: string) => client.post.mock.calls.filter((c) => c[0] === path)
const answer = (path: string, body: unknown) => {
  if (path === ENTITIES) return { items: (body as { entity_type?: string }).entity_type === 'org_unit' ? [DEPT] : [UNIT], next_cursor: null }
  if (path === API) return DRAFT
  if (path === `${API}/doc-1/submit`) return ISSUED
  throw new Error(`unexpected call ${path}`)
}

beforeEach(() => {
  client.get.mockReset()
  client.post.mockReset()
  // The form is the pane of the list of the requests, so the list is read too: an empty list answers it.
  client.get.mockImplementation(async (path: string) => (path === API ? { items: [], next_cursor: null } : DETAIL))
  client.post.mockImplementation(async (path: string, body: unknown) => answer(path, body))
})
afterEach(cleanup)

describe('purchase request form', () => {
  it('raises a request with its lines and shows the version of the draft', async () => {
    renderAt()
    await fill()
    fireEvent.click(screen.getByRole('button', { name: 'Save the draft' }))
    expect(await screen.findByTestId('pr-draft')).toHaveTextContent('Version 1')
    expect(callsTo(API)[0]?.[1]).toMatchObject({
      department_id: 'd-1', justification: 'Paper for the office', required_date: '2026-12-31', priority: 'normal',
      lines: [{ kind: 'material', description: 'A4 paper', quantity: '10', unit_id: 'u-1', estimated_unit_cost: '3.50' }],
    })
    // a material line carries none of the three fields of a work or a service line
    const sent = (callsTo(API)[0]?.[1] as { lines: Record<string, unknown>[] }).lines
    expect(sent[0]).not.toHaveProperty('scope')
    expect(sent[0]).not.toHaveProperty('deliverables')
    expect(sent[0]).not.toHaveProperty('completion_date')
    // the totals are the ones the server calculated, not ones the form computed
    expect(await screen.findByTestId('pr-total')).toHaveTextContent('Total: 35')
    expect(screen.getByTestId('pr-line-total-0')).toHaveTextContent('Line total: 35')
  })

  it('sends the scope, the deliverables and the completion date of a work line', async () => {
    renderAt()
    await screen.findByLabelText('Kind')
    // a material line shows none of the three fields
    expect(screen.queryByLabelText('Scope')).toBeNull()
    fireEvent.change(screen.getByLabelText('Kind'), { target: { value: 'work' } })
    expect(await screen.findByLabelText('Scope')).toBeInTheDocument()
    fireEvent.change(screen.getByLabelText('Scope'), { target: { value: 'Painting of the hall' } })
    fireEvent.change(screen.getByLabelText('Deliverables'), { target: { value: 'Two coats of paint' } })
    fireEvent.change(screen.getByLabelText('Completion date'), { target: { value: '2027-01-15' } })
    await fill()
    fireEvent.click(screen.getByRole('button', { name: 'Save the draft' }))
    await screen.findByTestId('pr-draft')
    const sent = (callsTo(API)[0]?.[1] as { lines: Record<string, unknown>[] }).lines
    expect(sent[0]).toMatchObject({
      kind: 'work', scope: 'Painting of the hall', deliverables: 'Two coats of paint', completion_date: '2027-01-15',
    })
  })

  it('shows the refusal of the server in words next to the field', async () => {
    client.post.mockImplementation(async (path: string) => {
      if (path === ENTITIES) return { items: [], next_cursor: null }
      // the paths the server answers with: the lines are numbered from 1
      throw {
        status: 422,
        message: 'Unprocessable Entity',
        details: [
          { field: 'lines[1].quantity', code: 'invalid' },
          { field: 'department_id', code: 'required' },
          { field: 'lines', code: 'required' },
        ],
      }
    })
    renderAt()
    await screen.findByLabelText('Quantity')
    fireEvent.click(screen.getByRole('button', { name: 'Save the draft' }))
    expect(await screen.findByText('Quantity: is not valid')).toBeInTheDocument()
    expect(screen.getByText('Department: is required')).toBeInTheDocument()
    expect(screen.getByTestId('pr-lines-error')).toHaveTextContent('Lines: is required')
  })

  it('takes the refusal of a removed line with it and keeps the rest next to their line', async () => {
    client.post.mockImplementation(async (path: string) => {
      if (path === ENTITIES) return { items: [], next_cursor: null }
      // the server numbers the lines from 1: the refusal of the first line and of the second one
      throw {
        status: 422,
        message: 'Unprocessable Entity',
        details: [
          { field: 'lines[1].quantity', code: 'invalid' },
          { field: 'lines[2].description', code: 'required' },
        ],
      }
    })
    renderAt()
    await screen.findByLabelText('Quantity')
    fireEvent.click(screen.getByRole('button', { name: 'Add a line' }))
    fireEvent.click(screen.getByRole('button', { name: 'Save the draft' }))
    expect(await screen.findByText('Quantity: is not valid')).toBeInTheDocument()
    expect(screen.getByText('Description: is required')).toBeInTheDocument()
    // the refusal of the removed line goes with it; the other one stays next to the line it names
    fireEvent.click(screen.getByRole('button', { name: 'Remove line 1' }))
    expect(screen.queryByText('Quantity: is not valid')).toBeNull()
    expect(screen.getByText('Description: is required')).toBeInTheDocument()
  })

  it('does not raise a second request and locks the saved draft', async () => {
    renderAt()
    await fill()
    fireEvent.click(screen.getByRole('button', { name: 'Save the draft' }))
    await screen.findByTestId('pr-draft')
    expect(callsTo(API)).toHaveLength(1)
    // the draft cannot be changed here: no route changes it yet
    expect(screen.getByLabelText('Quantity')).toHaveAttribute('readonly')
    expect(screen.getByLabelText('Description')).toHaveAttribute('readonly')
    const save = screen.getByRole('button', { name: 'Save the draft' })
    expect(save).toBeDisabled()
    expect(screen.getByTestId('pr-hint')).toHaveTextContent('cannot be changed')
    fireEvent.click(save)
    expect(callsTo(API)).toHaveLength(1)
  })

  it('shows the load error of the reference lists and reads them again on retry', async () => {
    let broken = true
    client.post.mockImplementation(async (path: string, body: unknown) => {
      if (path === ENTITIES && broken) throw { status: 500, message: 'the reference lists are down' }
      return answer(path, body)
    })
    renderAt()
    expect(await screen.findByText('Something went wrong loading this content.')).toBeInTheDocument()
    broken = false
    fireEvent.click(screen.getByRole('button', { name: 'Retry' }))
    expect(await screen.findByTestId(`${DEPARTMENT}-input`)).toBeInTheDocument()
  })

  it('submits the draft with its version, its hash and the same key when the submit is retried', async () => {
    let busy = true
    client.post.mockImplementation(async (path: string, body: unknown) => {
      if (path === `${API}/doc-1/submit` && busy) throw { status: 503, message: 'busy, retry shortly' }
      return answer(path, body)
    })
    renderAt()
    await fill()
    fireEvent.click(screen.getByRole('button', { name: 'Save the draft' }))
    await screen.findByTestId('pr-draft')
    // the form is locked, so the submit carries exactly the content that was saved
    expect(screen.getByLabelText('Quantity')).toHaveAttribute('readonly')
    fireEvent.click(screen.getByTestId('pr-submit'))
    expect(await screen.findByText('The server is busy. Try again in a moment.')).toBeInTheDocument()
    busy = false
    fireEvent.click(screen.getByTestId('pr-submit'))
    expect(await screen.findByTestId('pr-issued')).toHaveTextContent('PR-1')
    const submits = callsTo(`${API}/doc-1/submit`)
    expect(submits).toHaveLength(2)
    expect(submits[0]?.[1]).toMatchObject({ version_no: 1, content_hash: null })
    expect((submits[0]?.[1] as { idempotency_key: string }).idempotency_key).toBe((submits[1]?.[1] as { idempotency_key: string }).idempotency_key)
  })

  it('closes the submit after the request is issued and says why', async () => {
    renderAt()
    await fill()
    fireEvent.click(screen.getByRole('button', { name: 'Save the draft' }))
    await screen.findByTestId('pr-draft')
    fireEvent.click(screen.getByTestId('pr-submit'))
    await screen.findByTestId('pr-issued')
    // the request is issued: the submit is closed and the row says why
    const submit = screen.getByTestId('pr-submit')
    expect(submit).toBeDisabled()
    expect(screen.getByTestId('pr-hint')).toHaveTextContent('cannot be sent again')
    // a second click sends nothing
    fireEvent.click(submit)
    expect(callsTo(`${API}/doc-1/submit`)).toHaveLength(1)
  })

  it('renders no form without the write permission', () => {
    renderAt(['ProcurementRequestRead'])
    expect(screen.queryByRole('button', { name: 'Save the draft' })).toBeNull()
  })
})
