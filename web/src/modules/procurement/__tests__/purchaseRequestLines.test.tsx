// @vitest-environment jsdom
/** BP-PROCUREMENT-17: the line actions (officer, supplier, reference, cancel) of an approved request. */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react'
import { MemoryRouter, useRoutes } from 'react-router-dom'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import { procurementRouteObjects } from '../procurementRoutes'

expect.extend(jestDomMatchers)
vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid-p' }, isAuthenticated: true }),
}))
const toast = vi.hoisted(() => ({ success: vi.fn(), error: vi.fn(), info: vi.fn(), warning: vi.fn() }))
vi.mock('@/hooks/useToast', () => ({ useToast: () => toast }))
const client = vi.hoisted(() => ({ get: vi.fn(), post: vi.fn() }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client }))

const API = '/api/v1/modules/procurement/purchase-requests'
const ROW = { document_id: 'd-1', number: 'PR-1', status: 'approved', requester: 'u-1', version_no: 2, line_count: 2, updated_at: '2026-12-01T09:30:00Z' }
const DETAIL = { document_id: 'd-1', current_version_no: 2, state: 'approved', approved: true, fulfilment_status: null, decisions: [] }
const NO_HISTORY = { officer: [], supplier: [], procurement_document: [] }
const LINE = { document_id: 'd-1', line_no: 1, quantity: '4', fulfilled_quantity: '0', status: 'open', officer: null, supplier: null, procurement_document: null, cancelled: null, history: NO_HISTORY }

function Routes() {
  return useRoutes(procurementRouteObjects)
}
function renderAt(permissions: string[]) {
  const qc = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  return render(
    <QueryClientProvider client={qc}>
      <AccessStateProvider state={{ status: 'ready', info: { roles: [], platform_tenant: false, permissions } }}>
        <MemoryRouter initialEntries={['/admin/procurement/requests/d-1']}>
          <Routes />
        </MemoryRouter>
      </AccessStateProvider>
    </QueryClientProvider>,
  )
}

beforeEach(() => {
  client.get.mockReset()
  client.post.mockReset()
  client.get.mockImplementation(async (path: string) => {
    if (!path.startsWith(`${API}/`)) return { items: [ROW], next_cursor: null }
    return path.includes('/lines/') ? LINE : DETAIL
  })
})
afterEach(cleanup)

describe('purchase request line actions', () => {
  it('is not shown to a user without ProcurementLineRecord', async () => {
    renderAt(['ProcurementRequestRead'])
    expect(await screen.findByTestId('pr-detail')).toBeInTheDocument()
    expect(screen.queryByTestId('pr-line-section')).toBeNull()
  })

  it('posts the officer with an idempotency key and shows the saved line', async () => {
    client.post.mockResolvedValue({ replayed: false })
    renderAt(['ProcurementRequestRead', 'ProcurementLineRecord'])
    expect(await screen.findByTestId('pr-line-section')).toBeInTheDocument()
    const save = screen.getByRole('button', { name: 'Save' })
    expect(save).toBeDisabled()
    fireEvent.change(screen.getByRole('textbox'), { target: { value: 'u-7' } })
    fireEvent.click(save)
    await waitFor(() => expect(toast.success).toHaveBeenCalledWith('Saved.'))
    const [path, body] = client.post.mock.calls[0] as [string, Record<string, string>]
    expect(path).toBe(`${API}/d-1/lines/1/officer`)
    expect(body.officer_id).toBe('u-7')
    expect(body.idempotency_key).toMatch(/.+/)
  })

  it('says in words why an unapproved request refuses the line', async () => {
    client.post.mockRejectedValue({ status: 409, message: 'request refused', code: 'CONFLICT', details: { reason: 'not_approved' } })
    renderAt(['ProcurementRequestRead', 'ProcurementLineRecord'])
    await screen.findByTestId('pr-line-section')
    fireEvent.change(screen.getByRole('textbox'), { target: { value: 'u-7' } })
    fireEvent.click(screen.getByRole('button', { name: 'Save' }))
    expect(await screen.findByTestId('pr-line-error')).toHaveTextContent('not approved yet')
  })

  it('needs a reason before a line can be cancelled', async () => {
    renderAt(['ProcurementRequestRead', 'ProcurementLineRecord'])
    await screen.findByTestId('pr-line-section')
    fireEvent.click(screen.getByRole('button', { name: 'Cancel line' }))
    expect(screen.getByRole('button', { name: 'Save' })).toBeDisabled()
    fireEvent.change(screen.getByRole('textbox'), { target: { value: 'Supplier withdrew' } })
    expect(screen.getByRole('button', { name: 'Save' })).toBeEnabled()
  })

  it('shows every recorded event of the line, in the order recorded', async () => {
    const officer = { performer: 'ann', recorded_at: '2026-12-02T10:00:00Z', version_no: 2, user_id: 'u-7' }
    const officer2 = { performer: 'bob', recorded_at: '2026-12-03T11:30:00Z', version_no: 2, user_id: 'u-9' }
    client.get.mockImplementation(async (path: string) => {
      if (!path.startsWith(`${API}/`)) return { items: [ROW], next_cursor: null }
      if (path.includes('/lines/')) return { ...LINE, officer: officer2, history: { ...NO_HISTORY, officer: [officer, officer2] } }
      return DETAIL
    })
    renderAt(['ProcurementRequestRead', 'ProcurementLineRecord'])
    const history = await screen.findByTestId('pr-line-history')
    const items = history.querySelectorAll('li')
    expect(items).toHaveLength(2)
    expect(items[0]).toHaveTextContent('u-7')
    expect(items[1]).toHaveTextContent('u-9')
  })

  it('shows the reference kind in words, never as its code', async () => {
    const ref = { performer: 'ann', recorded_at: '2026-12-02T10:00:00Z', version_no: 2, kind: 'contract', identifier: 'C-1' }
    client.get.mockImplementation(async (path: string) => {
      if (!path.startsWith(`${API}/`)) return { items: [ROW], next_cursor: null }
      if (path.includes('/lines/')) return { ...LINE, procurement_document: ref, history: { ...NO_HISTORY, procurement_document: [ref] } }
      return DETAIL
    })
    renderAt(['ProcurementRequestRead', 'ProcurementLineRecord'])
    const current = await screen.findByTestId('pr-line-current')
    expect(current).toHaveTextContent('Contract C-1')
    expect(current).not.toHaveTextContent('contract')
    expect(screen.getByTestId('pr-line-history')).toHaveTextContent('Reference · Version 2 · ann')
    expect(screen.getByTestId('pr-line-history')).toHaveTextContent('Contract C-1')
    expect(screen.getByTestId('pr-line-history')).not.toHaveTextContent('contract C-1')
  })

  it('switches the line actions off once the request is closed or cancelled', async () => {
    client.get.mockImplementation(async (path: string) => {
      if (!path.startsWith(`${API}/`)) return { items: [ROW], next_cursor: null }
      return path.includes('/lines/') ? LINE : { ...DETAIL, fulfilment_status: 'closed' }
    })
    renderAt(['ProcurementRequestRead', 'ProcurementLineRecord'])
    await screen.findByTestId('pr-line-section')
    expect(screen.getByTestId('pr-line-closed')).toBeInTheDocument()
    expect(screen.getByRole('button', { name: 'Cancel line' })).toBeDisabled()
    expect(screen.getByRole('button', { name: 'Save' })).toBeDisabled()
  })
})
