// @vitest-environment jsdom
/** BP-PROCUREMENT-14: the purchase request list and the record in the detail pane (read only). */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react'
import { MemoryRouter, useRoutes } from 'react-router-dom'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import { procurementRouteObjects } from '../procurementRoutes'
import { procurementModuleDefinition } from '../index'

expect.extend(jestDomMatchers)
vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid-p' }, isAuthenticated: true }),
}))
const client = vi.hoisted(() => ({ get: vi.fn(), post: vi.fn() }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client }))

const API = '/api/v1/modules/procurement/purchase-requests'
const ROW = { document_id: 'd-1', number: 'PR-1', status: 'submitted', requester: 'u-1', version_no: 2, line_count: 3, updated_at: '2026-12-01T09:30:00Z' }
const DETAIL = {
  document_id: 'd-1', current_version_no: 2, state: 'approved', approved: true, fulfilment_status: 'partial',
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
    expect(procurementModuleDefinition.navItems[0]).toMatchObject({ to: '/admin/procurement/requests', permission: 'ProcurementRequestRead' })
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
