// @vitest-environment jsdom
/** HR slice H1, row W2 (BP-HR-03): the employee screens of the Chief HR Officer.
 *
 *  The list of the cards, the create of an employee (the org employee and the card in one server write), the card
 *  with its change log, and the answers of the server: a refusal that names a field stands under that field, a
 *  caller without the HR permission gets the same answer as for an unknown card.
 *
 *  Invented people only (D-261). */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { MemoryRouter, useRoutes } from 'react-router-dom'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import { ToastContainer } from '@/components/ui/Toast'
import { hrRouteObjects } from '../hrRoutes'

expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid-hr' }, isAuthenticated: true }),
}))
const clientMock = vi.hoisted(() => ({ get: vi.fn(), post: vi.fn(), patch: vi.fn(), put: vi.fn() }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))
const entitiesMock = vi.hoisted(() => ({ queryRecords: vi.fn() }))
vi.mock('@/api/entities', () => ({ entitiesApi: { queryRecords: entitiesMock.queryRecords } }))

const EMPLOYEES_PATH = '/api/v1/modules/hr/employees'

/** An invented card of the company (D-261: no real person). */
const CARD = {
  record_id: 'card-1',
  personnel_number: '000001',
  org_unit_id: 'unit-1',
  position_id: 'pos-1',
  surname: 'Invented',
  name: 'Employee',
  patronymic: 'Testovich',
  gender: 'male',
  status: 'working',
  iin: '000000000001',
  residence_address: 'Invented Street 1',
}

const UNIT = { record_id: 'unit-1', field_values: { name: 'Invented Unit', code: 'U-1' } }
const POSITION = { record_id: 'pos-1', field_values: { name: 'Invented Position', code: 'P-1' } }

/** The fake server: the list, one card, the change log and the org options. */
function fakeServer(options: { cards?: typeof CARD[]; card?: typeof CARD; history?: unknown[] } = {}) {
  const cards = options.cards ?? [CARD]
  clientMock.get.mockImplementation(async (path: string) => {
    if (path === `${EMPLOYEES_PATH}?` || path === EMPLOYEES_PATH) return { items: cards, next_cursor: null }
    if (path === `${EMPLOYEES_PATH}/card-1/history`) {
      return { items: options.history ?? [], truncated: false }
    }
    if (path === `${EMPLOYEES_PATH}/card-1`) return options.card ?? CARD
    return {}
  })
  entitiesMock.queryRecords.mockImplementation(async (type: string) => ({
    items: type === 'org_unit' ? [UNIT] : [POSITION],
    next_cursor: null,
  }))
}

/** The refusal of the server: the problem body of RFC 9457. The server MERGES the extension members into the top
 *  level of the body (`Letflow.Api.Error.serialise/1`), so the field a refusal names sits next to `detail`. */
/** The refusal of the server, as the client keeps it: the whole body of the problem.
 *
 *  The body is the one the server sends: a refused write answers with `Letflow.Modules.RouterKit.unprocessable/3`,
 *  which sends the human phrase "request refused" as the `detail` and the CODE of the refusal in the `reason`
 *  extension member; the extension members are MERGED into the top level of the body
 *  (`Letflow.Api.Error.serialise/1`), so the field a refusal names sits next to `detail`. A 403 and a 404 carry no
 *  code at all. */
function problem(status: number, code?: string, extensions?: Record<string, unknown>) {
  const detail = status === 403 ? 'not permitted' : status === 404 ? 'the requested resource was not found' : 'request refused'
  return {
    status,
    message: 'x',
    code: String(status),
    details: {
      type: 'about:blank',
      title: 'x',
      status,
      detail,
      ...(code ? { reason: code } : {}),
      ...(extensions ?? {}),
    },
  }
}

function Routes() {
  return useRoutes(hrRouteObjects)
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
        <ToastContainer />
      </AccessStateProvider>
    </QueryClientProvider>,
  )
}

beforeEach(() => {
  clientMock.get.mockReset()
  clientMock.post.mockReset()
  clientMock.patch.mockReset()
  entitiesMock.queryRecords.mockReset()
})
afterEach(() => cleanup())

describe('W2 the employee screens of the Chief HR Officer', () => {
  it('lists the cards with the personnel number, the name, the unit and the position', async () => {
    fakeServer()
    renderPage('/admin/hr/employees')
    expect(await screen.findByText('000001')).toBeInTheDocument()
    expect(screen.getByText('Invented Employee Testovich')).toBeInTheDocument()
    // the unit and the position are named, never shown as a raw id
    expect(screen.getByText('Invented Unit (U-1)')).toBeInTheDocument()
    expect(screen.getByText('Invented Position (P-1)')).toBeInTheDocument()
  })

  it('searches by the personnel number, the surname or the IIN as an exact match', async () => {
    fakeServer()
    renderPage('/admin/hr/employees')
    await screen.findByText('000001')

    fireEvent.change(screen.getByLabelText('Search by'), { target: { value: 'surname' } })
    fireEvent.change(screen.getByLabelText('Value'), { target: { value: 'Invented' } })
    fireEvent.click(screen.getByTestId('hr-employees-search'))

    await waitFor(() => {
      const calls = clientMock.get.mock.calls.filter(call => String(call[0]).startsWith(EMPLOYEES_PATH))
      expect(calls.length).toBeGreaterThan(1)
      expect(calls[calls.length - 1][1]).toEqual({ surname: 'Invented' })
    })
  })

  it('creates the employee and its card in one call and opens the card', async () => {
    fakeServer()
    clientMock.post.mockImplementation(async () => CARD)
    renderPage('/admin/hr/employees/new')
    await screen.findByLabelText('Surname')

    fireEvent.change(screen.getByLabelText('Unit'), { target: { value: 'unit-1' } })
    fireEvent.change(screen.getByLabelText('Position'), { target: { value: 'pos-1' } })
    fireEvent.change(screen.getByLabelText('Surname'), { target: { value: 'Invented' } })
    fireEvent.change(screen.getByLabelText('Name'), { target: { value: 'Employee' } })
    fireEvent.change(screen.getByLabelText('Gender'), { target: { value: 'male' } })
    fireEvent.change(screen.getByLabelText('IIN'), { target: { value: '000000000001' } })
    fireEvent.click(screen.getByTestId('hr-employee-create-save'))

    await waitFor(() => expect(clientMock.post).toHaveBeenCalledTimes(1))
    const [path, body] = clientMock.post.mock.calls[0]
    expect(path).toBe(EMPLOYEES_PATH)
    expect(body).toMatchObject({
      org_unit_id: 'unit-1',
      position_id: 'pos-1',
      surname: 'Invented',
      name: 'Employee',
      gender: 'male',
      status: 'candidate',
      iin: '000000000001',
    })
    // the card of the new employee opens
    expect(await screen.findByTestId('hr-employee-card-facts')).toBeInTheDocument()
  })

  it('shows the refusal of the server under the field it names', async () => {
    fakeServer()
    clientMock.post.mockImplementation(async () => {
      throw problem(422, 'field_invalid', { field: 'iin' })
    })
    renderPage('/admin/hr/employees/new')
    await screen.findByLabelText('Surname')

    fireEvent.change(screen.getByLabelText('Surname'), { target: { value: 'Invented' } })
    fireEvent.change(screen.getByLabelText('Name'), { target: { value: 'Employee' } })
    fireEvent.change(screen.getByLabelText('Gender'), { target: { value: 'male' } })
    fireEvent.click(screen.getByTestId('hr-employee-create-save'))

    const iin = await screen.findByLabelText('IIN')
    expect(iin.getAttribute('aria-invalid')).toBe('true')
    expect(await screen.findByText('This value is not accepted.')).toBeInTheDocument()
  })

  it('shows the refusal of a field that may not be changed under that field', async () => {
    fakeServer()
    clientMock.post.mockImplementation(async () => {
      throw problem(422, 'field_not_allowed', { field: 'iin' })
    })
    renderPage('/admin/hr/employees/new')
    await screen.findByLabelText('Surname')

    fireEvent.change(screen.getByLabelText('Surname'), { target: { value: 'Invented' } })
    fireEvent.change(screen.getByLabelText('Name'), { target: { value: 'Employee' } })
    fireEvent.change(screen.getByLabelText('Gender'), { target: { value: 'male' } })
    fireEvent.click(screen.getByTestId('hr-employee-create-save'))

    expect(await screen.findByText('This field cannot be changed here.')).toBeInTheDocument()
  })

  it('names the refusal above the form when the server names no field', async () => {
    fakeServer()
    clientMock.post.mockImplementation(async () => {
      throw problem(422, 'card_read_only')
    })
    renderPage('/admin/hr/employees/new')
    await screen.findByLabelText('Surname')

    fireEvent.change(screen.getByLabelText('Surname'), { target: { value: 'Invented' } })
    fireEvent.change(screen.getByLabelText('Name'), { target: { value: 'Employee' } })
    fireEvent.change(screen.getByLabelText('Gender'), { target: { value: 'male' } })
    fireEvent.click(screen.getByTestId('hr-employee-create-save'))

    expect(await screen.findByText('A dismissed card is read-only.')).toBeInTheDocument()
  })

  it('names the refusal of the save above the card when the server names no field', async () => {
    fakeServer()
    clientMock.patch.mockImplementation(async () => {
      throw problem(422, 'card_read_only')
    })
    renderPage('/admin/hr/employees/card-1')
    await screen.findByText('Invented Street 1')

    fireEvent.click(screen.getByTestId('hr-employee-card-edit'))
    fireEvent.change(await screen.findByLabelText('Residence address'), {
      target: { value: 'Invented Street 2' },
    })
    fireEvent.click(screen.getByTestId('hr-employee-card-save'))

    expect(await screen.findByText('A dismissed card is read-only.')).toBeInTheDocument()
  })

  it('shows the card with its personal sheet and its change log', async () => {
    fakeServer({
      history: [
        {
          field: 'residence_address',
          old_value: 'Invented Street 1',
          new_value: 'Invented Street 2',
          actor_id: 'u-1',
          actor_display_name: 'Invented Officer',
          changed_at: '2026-12-01T09:00:00Z',
        },
      ],
    })
    renderPage('/admin/hr/employees/card-1')
    expect(await screen.findByText('Invented Street 1')).toBeInTheDocument()

    fireEvent.click(screen.getByRole('tab', { name: 'History' }))
    expect(await screen.findByText('Invented Officer')).toBeInTheDocument()
    expect(screen.getByText('residence_address')).toBeInTheDocument()
    expect(screen.getByText('Invented Street 2')).toBeInTheDocument()
  })

  it('changes the card and writes the changed field', async () => {
    fakeServer()
    clientMock.patch.mockImplementation(async () => CARD)
    renderPage('/admin/hr/employees/card-1')
    await screen.findByText('Invented Street 1')

    fireEvent.click(screen.getByTestId('hr-employee-card-edit'))
    fireEvent.change(await screen.findByLabelText('Residence address'), {
      target: { value: 'Invented Street 2' },
    })
    fireEvent.click(screen.getByTestId('hr-employee-card-save'))

    await waitFor(() => expect(clientMock.patch).toHaveBeenCalledTimes(1))
    const [path, body] = clientMock.patch.mock.calls[0]
    expect(path).toBe(`${EMPLOYEES_PATH}/card-1`)
    expect(body).toMatchObject({ residence_address: 'Invented Street 2' })
    expect(await screen.findByText('The card is saved.')).toBeInTheDocument()
  })

  it('keeps a dismissed card read-only', async () => {
    fakeServer({ card: { ...CARD, status: 'dismissed' } })
    renderPage('/admin/hr/employees/card-1')
    expect(await screen.findByText('This card is closed: a dismissed card is read-only.')).toBeInTheDocument()
    expect(screen.queryByTestId('hr-employee-card-edit')).not.toBeInTheDocument()
  })

  it('names a search the server refuses', async () => {
    fakeServer()
    clientMock.get.mockImplementation(async (path: string) => {
      if (String(path).startsWith(EMPLOYEES_PATH)) throw problem(422, 'invalid_filter')
      return {}
    })
    renderPage('/admin/hr/employees')
    expect(await screen.findByText('The search filter is not valid.')).toBeInTheDocument()
  })

  it('refuses the list to a caller without the permission', async () => {
    fakeServer()
    clientMock.get.mockImplementation(async (path: string) => {
      if (String(path).startsWith(EMPLOYEES_PATH)) throw problem(403)
      return {}
    })
    renderPage('/admin/hr/employees')
    expect(await screen.findByTestId('permission-denied')).toBeInTheDocument()
    expect(screen.queryByText('000001')).not.toBeInTheDocument()
  })

  it('shows the same answer as for an unknown card to a caller without the permission', async () => {
    fakeServer()
    clientMock.get.mockImplementation(async (path: string) => {
      if (String(path).startsWith(EMPLOYEES_PATH)) throw problem(404)
      return {}
    })
    renderPage('/admin/hr/employees/card-1')
    expect(await screen.findByText('That employee card does not exist.')).toBeInTheDocument()
    expect(screen.queryByText('Invented Street 1')).not.toBeInTheDocument()
  })
})
