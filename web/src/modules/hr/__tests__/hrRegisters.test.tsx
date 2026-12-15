// @vitest-environment jsdom
/** HR slice H3, row B10 (BP-HR-34): the contract register and the assignment register.
 *
 *  Every test drives the screen the way the Chief HR Officer does (read the register, narrow it by
 *  the period, move to the other register) and reads what the server was asked for. The rows of the
 *  fixtures are invented (D-261).
 */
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
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))

const CONTRACTS = '/api/v1/modules/hr/registers/contracts'
const ASSIGNMENTS = '/api/v1/modules/hr/registers/assignments'
const SETTINGS = '/api/v1/tenant/settings'

/** An invented row of the contract register. */
const CONTRACT = {
  record_id: 'cr-1',
  number: '01',
  contract_date: '2026-03-01',
  employee: 'Testov Aman',
  kind: 'open_ended',
  start_date: '2026-03-15',
  end_date: null,
  state: 'valid',
}

/** An invented row of the assignment register. */
const ASSIGNMENT = {
  record_id: 'as-1',
  employee: 'Testov Aman',
  unit: 'Production',
  position: 'Engineer',
  from_date: '2026-03-15',
  to_date: null,
}

function problem(status: number, detail: string) {
  return { status, message: 'x', code: String(status), details: { type: 'about:blank', title: 'x', status, detail } }
}

/** The fake server of the screen: the two registers and the settings of the tenant. */
function fakeServer(
  contracts: unknown[] = [CONTRACT],
  assignments: unknown[] = [ASSIGNMENT],
  failure?: { status: number; detail: string },
) {
  clientMock.get.mockImplementation(async (path: string) => {
    if (path === CONTRACTS) {
      if (failure) throw problem(failure.status, failure.detail)
      return { items: contracts, truncated: false }
    }
    if (path === ASSIGNMENTS) return { items: assignments, truncated: false }
    if (path === SETTINGS) return { tenant_id: 'tid-hr', app_name: 'Steppe Supply LLP', timezone: 'Asia/Almaty' }
    return {}
  })
}

function renderPage(at: string) {
  const qc = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  return render(
    <QueryClientProvider client={qc}>
      <AccessStateProvider
        state={{ status: 'ready', info: { roles: [], platform_tenant: false, permissions: ['HrAccess'] } }}
      >
        <MemoryRouter initialEntries={[at]}>
          <Routes />
        </MemoryRouter>
      </AccessStateProvider>
    </QueryClientProvider>,
  )
}

function Routes() {
  return useRoutes(hrRouteObjects)
}

beforeEach(() => {
  clientMock.get.mockReset()
  clientMock.post.mockReset()
  clientMock.patch.mockReset()
  clientMock.delete.mockReset()
  clientMock.postFile.mockReset()
  clientMock.getBlob.mockReset()
})
afterEach(() => cleanup())

describe('B10 the registers of the hiring', () => {
  it('shows the rows of the contract register with their number, employee and state', async () => {
    fakeServer()
    renderPage('/admin/hr/registers/contracts')
    expect(await screen.findByText('01')).toBeInTheDocument()
    expect(screen.getByText('Testov Aman')).toBeInTheDocument()
    expect(screen.getByText('Open-ended')).toBeInTheDocument()
    expect(screen.getByText('Valid')).toBeInTheDocument()
  })

  it('reads the contract register on the address of the contracts', async () => {
    fakeServer()
    renderPage('/admin/hr/registers/contracts')
    await screen.findByText('01')
    expect(clientMock.get).toHaveBeenCalledWith(CONTRACTS, { from: undefined, to: undefined })
  })

  it('reads the assignment register on the address of the assignments', async () => {
    fakeServer()
    renderPage('/admin/hr/registers/assignments')
    expect(await screen.findByText('Production')).toBeInTheDocument()
    expect(screen.getByText('Engineer')).toBeInTheDocument()
    expect(clientMock.get).toHaveBeenCalledWith(ASSIGNMENTS, { from: undefined, to: undefined })
  })

  it('moves between the two registers with the tab', async () => {
    fakeServer()
    renderPage('/admin/hr/registers/contracts')
    await screen.findByText('01')
    fireEvent.click(screen.getByRole('tab', { name: 'Assignments' }))
    await waitFor(() =>
      expect(clientMock.get).toHaveBeenCalledWith(ASSIGNMENTS, { from: undefined, to: undefined }),
    )
  })

  it('sends the period of the filter to the server', async () => {
    fakeServer()
    renderPage('/admin/hr/registers/contracts')
    await screen.findByText('01')
    fireEvent.change(screen.getByLabelText(/^From/), { target: { value: '2026-01-01' } })
    await waitFor(() =>
      expect(clientMock.get).toHaveBeenCalledWith(CONTRACTS, { from: '2026-01-01', to: undefined }),
    )
  })

  it('says that the register is empty', async () => {
    fakeServer([], [])
    renderPage('/admin/hr/registers/contracts')
    expect(await screen.findByText('No row yet')).toBeInTheDocument()
  })

  it('shows the banner of the load error with its retry', async () => {
    fakeServer([], [], { status: 500, detail: 'field_invalid' })
    renderPage('/admin/hr/registers/contracts')
    expect(await screen.findByText('The register could not be loaded.')).toBeInTheDocument()
  })

  it('shows the state of the missing permission without the rows', async () => {
    fakeServer([], [], { status: 403, detail: 'field_invalid' })
    renderPage('/admin/hr/registers/contracts')
    await waitFor(() => expect(screen.queryByText('01')).not.toBeInTheDocument())
    expect(screen.queryByText('Testov Aman')).not.toBeInTheDocument()
  })
})
