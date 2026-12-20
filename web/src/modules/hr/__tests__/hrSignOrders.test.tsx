// @vitest-environment jsdom
/** T-4699 (BP-HR-72): the director reads and prints the orders waiting for signature in the EXISTING order
 *  register, read-only. The orders of the fixtures are invented (D-261). */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { MemoryRouter, useRoutes } from 'react-router-dom'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import { hrRouteObjects } from '../hrRoutes'

expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid-hr' }, isAuthenticated: true }),
}))
const clientMock = vi.hoisted(() => ({
  get: vi.fn(),
  put: vi.fn(),
  post: vi.fn(),
  patch: vi.fn(),
  delete: vi.fn(),
  postFile: vi.fn(),
  getBlob: vi.fn(),
}))
const saveBlobMock = vi.hoisted(() => vi.fn())
vi.mock('@/lib/saveBlob', () => ({ saveBlob: saveBlobMock }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))

const BASE = '/api/v1/modules/hr'
const ROW = {
  id: 'o-1',
  kind: 'bonus',
  number: 'HR-2026-03-К',
  order_date: '2026-12-01',
  employee: 'Aidar B. +1',
  state: 'approved',
}
const ONE = {
  id: 'o-1',
  kind: 'bonus',
  state: 'approved',
  title: 'Quarter bonus',
  number: 'HR-2026-03-К',
  order_date: '2026-12-01',
  basis: 'Plan of the quarter',
}

function fakeServer(listStatus?: number, oneStatus?: number) {
  clientMock.get.mockImplementation(async (path: string) => {
    if (path === `${BASE}/orders-for-signature`) {
      if (listStatus) throw { status: listStatus, message: 'x' }
      return { items: [ROW], truncated: false }
    }
    if (path === `${BASE}/orders-for-signature/o-1`) {
      if (oneStatus) throw { status: oneStatus, message: 'x' }
      return ONE
    }
    if (path === '/api/v1/tenant/settings') return { tenant_id: 'tid-hr', timezone: 'Asia/Almaty' }
    return { items: [], truncated: false }
  })
  clientMock.postFile.mockResolvedValue({ blob: new Blob(['pdf']), contentType: 'application/pdf', contentDisposition: null })
}

function renderAt(at: string, permissions: string[]) {
  const qc = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  const Routes = () => useRoutes(hrRouteObjects)
  return render(
    <QueryClientProvider client={qc}>
      <AccessStateProvider state={{ status: 'ready', info: { roles: [], platform_tenant: false, permissions } }}>
        <MemoryRouter initialEntries={[at]}>
          <Routes />
        </MemoryRouter>
      </AccessStateProvider>
    </QueryClientProvider>,
  )
}

beforeEach(() => {
  for (const m of Object.values(clientMock)) m.mockReset()
  saveBlobMock.mockReset()
})
afterEach(() => cleanup())

describe('the director reads the order register', () => {
  it('shows the waiting orders with the D3 columns, from the sign-read route only', async () => {
    fakeServer()
    renderAt('/admin/hr/orders', ['HrOrdersSignRead'])
    expect(await screen.findByText('Orders waiting for signature')).toBeInTheDocument()
    expect(await screen.findByText('HR-2026-03-К')).toBeInTheDocument()
    expect(screen.getByText('Aidar B. +1')).toBeInTheDocument()
    expect(screen.getByText('Bonus')).toBeInTheDocument()
    expect(screen.getByTestId('hr-order-state-o-1')).toHaveTextContent('Approved')
    // the ready filter is on by default
    expect(screen.getByLabelText('State')).toHaveValue('waiting')
    const paths = clientMock.get.mock.calls.map((c) => c[0] as string)
    expect(paths).toContain(`${BASE}/orders-for-signature`)
    expect(paths).not.toContain(`${BASE}/orders`)
  })

  it('opens the order read-only: printed fields, one Print action, no write buttons', async () => {
    fakeServer()
    renderAt('/admin/hr/orders/o-1', ['HrOrdersSignRead'])
    expect(await screen.findByTestId('hr-sign-order-fields')).toHaveTextContent('Plan of the quarter')
    expect(screen.getByTestId('hr-sign-order-print')).toBeInTheDocument()
    for (const id of ['hr-orders-new', 'hr-orders-print-register', 'hr-orders-print-empty', 'hr-order-print']) {
      expect(screen.queryByTestId(id)).not.toBeInTheDocument()
    }
    for (const name of [/approve/i, /execute/i, /cancel/i, /delete/i, /save/i, /close/i]) {
      expect(screen.queryByRole('button', { name })).not.toBeInTheDocument()
    }
  })

  it('prints on the sign-read route', async () => {
    fakeServer()
    renderAt('/admin/hr/orders/o-1', ['HrOrdersSignRead'])
    fireEvent.click(await screen.findByTestId('hr-sign-order-print'))
    fireEvent.click((await screen.findAllByRole('menuitem'))[0])
    await waitFor(() => expect(clientMock.postFile).toHaveBeenCalled())
    expect(clientMock.postFile.mock.calls[0][0]).toContain(`${BASE}/orders-for-signature/o-1/print?format=pdf`)
    expect(clientMock.post).not.toHaveBeenCalled()
  })

  it('shows the ordinary not-found state when the server answers 404', async () => {
    fakeServer(undefined, 404)
    renderAt('/admin/hr/orders/o-1', ['HrOrdersSignRead'])
    expect(await screen.findByText('The order could not be loaded.')).toBeInTheDocument()
    expect(screen.queryByTestId('hr-sign-order-print')).not.toBeInTheDocument()
  })
})

describe('the other readers of the register', () => {
  it('keeps the full register for the Chief HR Officer, with one more filter', async () => {
    fakeServer()
    renderAt('/admin/hr/orders', ['HrAccess', 'HrOrdersSignRead'])
    expect(await screen.findByTestId('hr-orders-new')).toBeInTheDocument()
    expect(screen.getByLabelText('State')).toHaveValue('')
    expect(screen.getByRole('option', { name: 'Waiting for signature' })).toBeInTheDocument()
    expect(clientMock.get.mock.calls.map((c) => c[0])).not.toContain(`${BASE}/orders-for-signature`)
  })

  it('refuses a user with neither permission', async () => {
    fakeServer()
    renderAt('/admin/hr/orders', ['TasksRead'])
    await waitFor(() => expect(screen.queryByTestId('hr-orders-new')).not.toBeInTheDocument())
    expect(screen.queryByText('Orders waiting for signature')).not.toBeInTheDocument()
    expect(clientMock.get).not.toHaveBeenCalled()
  })
})
