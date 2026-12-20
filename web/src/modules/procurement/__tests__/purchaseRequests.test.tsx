// @vitest-environment jsdom
/** BP-PROCUREMENT-14: the purchase request list and the record in the detail pane (read only). */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react'
import { MemoryRouter, useRoutes } from 'react-router-dom'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import { procurementRouteObjects } from '../procurementRoutes'
import { MENU_BASELINE } from '@/test-utils/menuBaseline'

expect.extend(jestDomMatchers)
vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid-p' }, isAuthenticated: true }),
}))
const client = vi.hoisted(() => ({ get: vi.fn(), post: vi.fn() }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client }))

const toast = vi.hoisted(() => ({ success: vi.fn(), error: vi.fn(), info: vi.fn(), warning: vi.fn() }))
vi.mock('@/hooks/useToast', () => ({ useToast: () => toast }))

const API = '/api/v1/modules/procurement/purchase-requests'
const ENTITIES = '/api/v1/entities/query'
const ROW = { document_id: 'd-1', number: 'PR-1', status: 'submitted', requester: 'u-1', version_no: 2, line_count: 3, updated_at: '2026-12-01T09:30:00Z' }
const DETAIL = {
  document_id: 'd-1', current_version_no: 2, state: 'approved', approved: true, content_hash: 'h'.repeat(64), fulfilment_status: 'partial',
  decisions: [{ decision: 'approve', version_no: 2, performer: 'u-9', decided_at: '2026-12-02T10:00:00Z' }],
}

function Routes() {
  return useRoutes(procurementRouteObjects)
}
function renderAt(path: string, permissions = ['ProcurementRequestRead']) {
  const qc = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  return render(
    <QueryClientProvider client={qc}>
      <AccessStateProvider state={{ status: 'ready', info: { roles: [], platform_tenant: false, permissions } }}>
        <MemoryRouter initialEntries={[path]}>
          <Routes />
        </MemoryRouter>
      </AccessStateProvider>
    </QueryClientProvider>,
  )
}

beforeEach(() => {
  client.get.mockReset()
  client.post.mockReset()
  client.get.mockImplementation(async (path: string) => (path.startsWith(`${API}/`) ? DETAIL : { items: [ROW], next_cursor: null }))
})
afterEach(cleanup)

describe('purchase requests screen', () => {
  it('lists the rows and shows the first request in the detail pane', async () => {
    renderAt('/admin/procurement/requests')
    expect(await screen.findByText('PR-1')).toBeInTheDocument()
    expect(screen.getByTestId('pr-row-status-d-1')).toHaveTextContent('Submitted')
    fireEvent.click(screen.getByText('PR-1'))
    expect(await screen.findByTestId('pr-detail')).toBeInTheDocument()
    expect(screen.getByTestId('pr-fulfilment')).toHaveTextContent('Partly fulfilled')
    expect(client.get).toHaveBeenCalledWith(`${API}/d-1`)
  })

  it('sends the status filter to the server', async () => {
    renderAt('/admin/procurement/requests?status=approved')
    await screen.findByText('PR-1')
    expect(client.get).toHaveBeenCalledWith(`${API}?status=approved`)
  })

  it('shows a retryable error when the selected request fails to load', async () => {
    let failedDetail = false
    client.get.mockImplementation(async (path: string) => {
      if (path.startsWith(`${API}/`) && !failedDetail) {
        failedDetail = true
        throw { status: 500 }
      }
      return path.startsWith(`${API}/`) ? DETAIL : { items: [ROW], next_cursor: null }
    })
    renderAt('/admin/procurement/requests')
    fireEvent.click(await screen.findByText('PR-1'))
    const retry = await screen.findByRole('button', { name: 'Retry' })
    expect(screen.queryByText('Pick a request')).toBeNull()
    client.get.mockImplementation(async () => DETAIL)
    fireEvent.click(retry)
    expect(await screen.findByTestId('pr-detail')).toBeInTheDocument()
  })

  it('shows the empty state and the load error with a retry', async () => {
    client.get.mockResolvedValueOnce({ items: [], next_cursor: null })
    renderAt('/admin/procurement/requests')
    expect(await screen.findByText('No purchase requests')).toBeInTheDocument()
    cleanup()
    client.get.mockReset()
    client.get.mockRejectedValue({ status: 500 })
    renderAt('/admin/procurement/requests')
    await waitFor(() => expect(screen.getAllByRole('button', { name: 'Retry' }).length).toBeGreaterThan(0))
  })

  it('renders no screen without ProcurementRequestRead and offers the nav item only to a holder', () => {
    renderAt('/admin/procurement/requests', [])
    expect(screen.queryByText('Purchase requests')).toBeNull()
    expect(client.get).not.toHaveBeenCalled()
    expect(MENU_BASELINE.procurement[0]).toMatchObject({ to: '/admin/procurement/requests', permission: 'ProcurementRequestRead' })
  })

  it('offers the new request action to a holder of the write permission and opens the form', async () => {
    // The reference lists of the form are answered, so the form itself renders (not its loading state).
    client.post.mockResolvedValue({ items: [], next_cursor: null })
    renderAt('/admin/procurement/requests', ['ProcurementRequestRead', 'ProcurementRequestWrite'])
    await screen.findByText('PR-1')
    fireEvent.click(screen.getByRole('button', { name: 'New purchase request' }))
    expect(await screen.findByTestId('pr-save')).toBeInTheDocument()
  })

  it('offers the new request action to nobody without the write permission', async () => {
    renderAt('/admin/procurement/requests', ['ProcurementRequestRead'])
    await screen.findByText('PR-1')
    expect(screen.queryByRole('button', { name: 'New purchase request' })).toBeNull()
  })
})

describe('decision actions on one version', () => {
  const SUBMITTED = { ...DETAIL, state: 'submitted', approved: false, decisions: [] }
  const asDecider = (d: object = SUBMITTED) =>
    client.get.mockImplementation(async (path: string) => (path.startsWith(`${API}/`) ? d : { items: [ROW], next_cursor: null }))
  const DECIDE = ['ProcurementRequestRead', 'ProcurementRequestDecide']

  it('sends approve, reject and return bound to the issued version and its hash', async () => {
    for (const kind of ['approve', 'reject', 'return']) {
      cleanup()
      client.post.mockReset()
      client.post.mockResolvedValue({})
      asDecider()
      renderAt('/admin/procurement/requests/d-1', DECIDE)
      fireEvent.click(await screen.findByTestId(`pr-decide-${kind}`))
      await waitFor(() => expect(client.post).toHaveBeenCalledTimes(1))
      expect(client.post).toHaveBeenCalledWith(`${API}/d-1/decisions`, expect.objectContaining({ decision: kind, version_no: 2, content_hash: 'h'.repeat(64), idempotency_key: expect.any(String) }))
    }
  })

  it('disables all three actions while a decision is pending and marks the pressed one as loading', async () => {
    client.post.mockReset()
    client.post.mockReturnValue(new Promise(() => {}))
    asDecider()
    renderAt('/admin/procurement/requests/d-1', DECIDE)
    fireEvent.click(await screen.findByTestId('pr-decide-reject'))
    await waitFor(() => expect(screen.getByTestId('pr-decide-approve')).toBeDisabled())
    expect(screen.getByTestId('pr-decide-reject')).toBeDisabled()
    expect(screen.getByTestId('pr-decide-return')).toBeDisabled()
    expect(screen.getByTestId('pr-decide-reject')).toHaveAttribute('aria-busy', 'true')
    expect(screen.getByTestId('pr-decide-approve')).not.toHaveAttribute('aria-busy')
  })

  it('offers no action to a reader, nor on a request that is not submitted', async () => {
    asDecider()
    renderAt('/admin/procurement/requests/d-1')
    await screen.findByTestId('pr-detail')
    expect(screen.queryByTestId('pr-decide')).toBeNull()
    cleanup()
    asDecider(DETAIL)
    renderAt('/admin/procurement/requests/d-1', DECIDE)
    await screen.findByTestId('pr-detail')
    expect(screen.queryByTestId('pr-decide')).toBeNull()
  })

  it('says in words that a requester cannot decide their own request', async () => {
    client.post.mockRejectedValue({ status: 403, details: { reason: 'self_decision' } })
    asDecider()
    renderAt('/admin/procurement/requests/d-1', DECIDE)
    fireEvent.click(await screen.findByTestId('pr-decide-approve'))
    expect(await screen.findByTestId('pr-refusal')).toHaveTextContent('You raised this request, so you cannot decide it')
  })

  it('clears a refusal when the user opens another request', async () => {
    client.post.mockRejectedValue({ status: 403, details: { reason: 'self_decision' } })
    client.get.mockImplementation(async (path: string) =>
      path.startsWith(`${API}/`) ? SUBMITTED : { items: [ROW, { ...ROW, document_id: 'd-2', number: 'PR-2' }], next_cursor: null })
    renderAt('/admin/procurement/requests/d-1', DECIDE)
    fireEvent.click(await screen.findByTestId('pr-decide-approve'))
    await screen.findByTestId('pr-refusal')
    fireEvent.click(screen.getByText('PR-2'))
    await waitFor(() => expect(screen.queryByTestId('pr-refusal')).toBeNull())
  })

  it('shows the closed-version refusal and a generic failure in words', async () => {
    client.post.mockRejectedValueOnce({ status: 409, details: { reason: 'version_closed' } })
    asDecider()
    renderAt('/admin/procurement/requests/d-1', DECIDE)
    fireEvent.click(await screen.findByTestId('pr-decide-reject'))
    expect(await screen.findByTestId('pr-refusal')).toHaveTextContent('already rejected or returned')
    client.post.mockRejectedValueOnce({ status: 500 })
    fireEvent.click(screen.getByTestId('pr-decide-reject'))
    await waitFor(() => expect(screen.getByTestId('pr-refusal')).toHaveTextContent('could not be saved'))
  })

  it('reloads the record and the list after a recorded decision, with a confirmation', async () => {
    let decided = false
    client.post.mockImplementation(async () => { decided = true; return {} })
    client.get.mockImplementation(async (path: string) =>
      path.startsWith(`${API}/`) ? (decided ? { ...SUBMITTED, state: 'approved' } : SUBMITTED) : { items: [ROW], next_cursor: null })
    renderAt('/admin/procurement/requests/d-1', DECIDE)
    fireEvent.click(await screen.findByTestId('pr-decide-approve'))
    await waitFor(() => expect(screen.queryByTestId('pr-decide')).toBeNull())
    expect(client.get.mock.calls.filter((c) => c[0] === `${API}/d-1`).length).toBeGreaterThanOrEqual(2)
    expect(client.get.mock.calls.filter((c) => c[0] === API).length).toBeGreaterThanOrEqual(2)
    await waitFor(() => expect(toast.success).toHaveBeenCalledWith('Decision recorded: approved.'))
  })

  it('reuses one idempotency key on a retry of the same decision and reloads after a refusal', async () => {
    client.post.mockReset()
    client.post.mockRejectedValue({ status: 500 })
    asDecider()
    renderAt('/admin/procurement/requests/d-1', DECIDE)
    fireEvent.click(await screen.findByTestId('pr-decide-approve'))
    await waitFor(() => expect(screen.getByTestId('pr-refusal')).toBeInTheDocument())
    fireEvent.click(screen.getByTestId('pr-decide-approve'))
    await waitFor(() => expect(client.post).toHaveBeenCalledTimes(2))
    const keys = client.post.mock.calls.map((c) => (c[1] as { idempotency_key: string }).idempotency_key)
    expect(keys[0]).toBe(keys[1])
    expect(client.get.mock.calls.filter((c) => c[0] === `${API}/d-1`).length).toBeGreaterThanOrEqual(2)
  })
})

describe('the form of a new request is the pane of the list', () => {
  const WRITE = ['ProcurementRequestRead', 'ProcurementRequestWrite']
  // The pickers of the form read the reference lists; an empty list answers them.
  beforeEach(() => {
    client.post.mockImplementation(async (path: string) => (path === ENTITIES ? { items: [], next_cursor: null } : {}))
  })

  it('the list stays on the screen while the form is open in its pane', async () => {
    renderAt('/admin/procurement/requests/new', WRITE)
    // the pane of the form is open beside the list of the requests
    expect(await screen.findByTestId('pr-save')).toBeInTheDocument()
    expect(screen.getByTestId('registry')).toHaveAttribute('data-detail', 'open')
    // the list of the requests is on the screen and is not a page of its own
    expect(await screen.findByText('PR-1')).toBeInTheDocument()
  })

  it('an unsaved form keeps the Escape key: the pane does not close', async () => {
    renderAt('/admin/procurement/requests/new', WRITE)
    const justification = await screen.findByLabelText('Justification')
    fireEvent.change(justification, { target: { value: 'Paper for the office' } })
    fireEvent.keyDown(screen.getByTestId('registry'), { key: 'Escape' })
    // nothing the user wrote is dropped by a key he pressed to leave a field
    expect((screen.getByLabelText('Justification') as HTMLTextAreaElement).value).toBe('Paper for the office')
  })

  it('a form without an unsaved change closes its pane with the Escape key', async () => {
    renderAt('/admin/procurement/requests/new', WRITE)
    await screen.findByTestId('pr-save')
    fireEvent.keyDown(screen.getByTestId('registry'), { key: 'Escape' })
    await waitFor(() => expect(screen.queryByTestId('pr-save')).not.toBeInTheDocument())
  })

  it('the Cancel of the form closes the pane of the list', async () => {
    renderAt('/admin/procurement/requests/new', WRITE)
    await screen.findByTestId('pr-save')
    // the form is the pane of the list: the list shows no close button on a wide host, so the form has one
    fireEvent.click(screen.getByTestId('pr-cancel'))
    await waitFor(() => expect(screen.queryByTestId('pr-save')).not.toBeInTheDocument())
    // the list of the requests is on the screen again
    expect(await screen.findByText('PR-1')).toBeInTheDocument()
  })
})

describe('the pane of the record is keyed by the id of the record', () => {
  const LINE = {
    line_no: 1, quantity: '1', fulfilled_quantity: '0', status: null,
    officer: null, supplier: null, procurement_document: null, cancelled: null,
    history: { officer: [], supplier: [], procurement_document: [] },
  }
  // The two requests answer a version of their own, so the reader knows which one is open.
  const withLines = () =>
    client.get.mockImplementation(async (path: string) => {
      if (/\/purchase-requests\/[^/]+\/lines\/\d+$/.test(path)) return LINE
      if (path.startsWith(`${API}/`)) return path.endsWith('/d-2') ? { ...DETAIL, current_version_no: 42 } : { ...DETAIL, current_version_no: 7 }
      return { items: [ROW, { ...ROW, document_id: 'd-2', number: 'PR-2' }], next_cursor: null }
    })

  it('the lines of the record that comes back start from their own line', async () => {
    withLines()
    renderAt('/admin/procurement/requests/d-1', ['ProcurementRequestRead', 'ProcurementLineRecord'])
    await screen.findByTestId('pr-line-section')
    // the other request is read once, so it is in the cache: its pane opens without a loading state
    fireEvent.click(screen.getByText('PR-2'))
    await screen.findByText('42')
    // the user picks the second line of that request and types a value in it
    fireEvent.change(screen.getByLabelText('Line'), { target: { value: '2' } })
    fireEvent.change(screen.getByLabelText('Officer user id'), { target: { value: 'u-7' } })
    expect((screen.getByLabelText('Line') as HTMLSelectElement).value).toBe('2')
    // the first request comes back: it is in the cache too, so its pane opens without a loading state
    fireEvent.click(screen.getByText('PR-1'))
    await screen.findByText('7')
    // the lines start from the first line again: the state of the other request does not carry into it
    expect((screen.getByLabelText('Line') as HTMLSelectElement).value).toBe('1')
    expect((screen.getByLabelText('Officer user id') as HTMLInputElement).value).toBe('')
  })
})
