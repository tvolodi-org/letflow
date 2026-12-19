// @vitest-environment jsdom
/** T-4750: the "New order" menu of the order register.
 *
 *  The menu is built from the REGISTRY of the server (`GET /api/v1/modules/hr/order-kinds`), so it
 *  offers every kind the module knows and every kind opens its own start: the draft of the kind, the
 *  hiring process, the tab of the card of the chosen employee (the leave and the dismissal) and the
 *  cancelling section of the chosen order (the cancellation). A kind the caller may not create is not
 *  shown; a kind with no start in the web yet shows disabled with its reason.
 *
 *  Every test drives the menu the way the Chief HR Officer does and reads what the server was asked
 *  for and where the address went. The orders and the cards of the fixtures are invented (D-261).
 */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { MemoryRouter, useLocation, useRoutes } from 'react-router-dom'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import { ToastContainer } from '@/components/ui/Toast'
import { hrRouteObjects } from '../hrRoutes'
import { HrNewOrderMenu } from '../HrNewOrderMenu'
import { HrIntlProvider } from '../hrMessages'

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

const KINDS = '/api/v1/modules/hr/order-kinds'
const LIST = '/api/v1/modules/hr/orders'
const EMPLOYEES = '/api/v1/modules/hr/employees'
const SETTINGS = '/api/v1/tenant/settings'

const CARD = { record_id: 'c-1', surname: 'Invented', name: 'Employee', personnel_number: '000001', iin: '900101300123' }
const APPROVED = {
  record_id: 'o-1',
  kind: 'bonus',
  series: 'k',
  state: 'approved',
  order_date: '2026-12-01',
  basis: 'Plan of the quarter',
  employees: ['c-1'],
  number: 'HR-2026-03-К',
}
/** A closed order: the server cancels an approved, a printed or a closed order, so the picker of the
 *  cancellation offers it too. */
const CLOSED = {
  record_id: 'o-2',
  kind: 'bonus',
  series: 'k',
  state: 'closed',
  order_date: '2026-11-30',
  basis: 'Plan of the quarter',
  employees: ['c-1'],
  number: 'HR-2026-04-К',
}

/** The kinds of the registry, with the start of each one (the answer of the server). */
const REGISTRY = [
  { kind: 'bonus', available: true, start: 'draft', permission: 'HrAccess' },
  { kind: 'cancellation', available: true, start: 'cancel_order', permission: 'HrAccess' },
  {
    kind: 'dismissal',
    available: true,
    start: 'employee_tab',
    tab: 'dismissal',
    types: ['agreement', 'probation_failed'],
    permission: 'HrAccess',
  },
  { kind: 'hiring', available: true, start: 'hiring', permission: 'HrAccess' },
  { kind: 'leave', available: true, start: 'employee_tab', tab: 'leave', permission: 'HrAccess' },
  { kind: 'business_trip', available: true, start: 'draft', permission: 'HrAccess' },
  { kind: 'overtime', available: true, start: 'draft', permission: 'HrAccess' },
  { kind: 'weekend_work', available: true, start: 'draft', permission: 'HrAccess' },
]

function fakeServer(
  kinds: unknown[] = REGISTRY,
  options: {
    kinds?: 'normal' | 'pending' | 'error'
    list?: 'normal' | 'pending' | 'empty' | 'truncated'
  } = {},
) {
  clientMock.get.mockImplementation(async (path: string) => {
    if (path === KINDS) {
      if (options.kinds === 'pending') return new Promise(() => undefined)
      if (options.kinds === 'error') throw new Error('the server refused the registry of the kinds')
      return { items: kinds }
    }
    if (path === LIST) {
      if (options.list === 'pending') return new Promise(() => undefined)
      if (options.list === 'empty') return { items: [], truncated: false }
      if (options.list === 'truncated') return { items: [APPROVED], truncated: true }
      return { items: [APPROVED, CLOSED], truncated: false }
    }
    if (path === `${LIST}/o-1`) return APPROVED
    if (path === EMPLOYEES) return { items: [CARD], next_cursor: null }
    if (path === SETTINGS) return { tenant_id: 'tid-hr', app_name: 'Steppe Supply LLP', timezone: 'Asia/Almaty' }
    return {}
  })
  clientMock.post.mockImplementation(async (path: string) => {
    if (String(path).startsWith('/api/v1/modules/hr/hirings')) return { id: 'h-1', state: 'open', steps: [] }
    return APPROVED
  })
  clientMock.getBlob.mockResolvedValue({
    blob: new Blob(['pdf']),
    contentType: 'application/pdf',
    contentDisposition: null,
    headers: new Headers(),
  })
}

/** The address of the screen, so a test reads where the start of a kind went. */
function LocationDisplay() {
  const location = useLocation()
  return <div data-testid="location">{`${location.pathname}${location.search}`}</div>
}

function renderPage(at: string, permissions = ['HrAccess']) {
  const qc = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  return render(
    <QueryClientProvider client={qc}>
      <AccessStateProvider
        state={{ status: 'ready', info: { roles: [], platform_tenant: false, permissions } }}
      >
        <MemoryRouter initialEntries={[at]}>
          <Routes />
          <LocationDisplay />
        </MemoryRouter>
        <ToastContainer />
      </AccessStateProvider>
    </QueryClientProvider>,
  )
}

function Routes() {
  return useRoutes(hrRouteObjects)
}

/** Opens the menu of the register and waits for the kinds of the registry (the server reads them). */
async function openMenu(): Promise<void> {
  await screen.findByTestId('hr-orders-new')
  fireEvent.click(screen.getByTestId('hr-orders-new'))
  await screen.findByTestId('hr-orders-new-bonus')
}

/** The officer chooses the card of the order in the dialog of the employee picker. */
async function chooseEmployee(): Promise<void> {
  fireEvent.change(document.querySelector('[name="hr-new-order-employee"]') as HTMLInputElement, {
    target: { value: '000001' },
  })
  fireEvent.click(screen.getByTestId('hr-new-order-employee-search'))
  fireEvent.click(await screen.findByTestId('hr-new-order-employee-opt-0'))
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

describe('T-4750 the "New order" menu of the register', () => {
  it('offers every kind of the registry, in the wording of the UI language', async () => {
    fakeServer()
    renderPage('/admin/hr/orders')
    await openMenu()

    const menu = within(screen.getByTestId('hr-orders-new-menu'))
    for (const label of [
      'Bonus',
      'Work on a day off',
      'Overtime',
      'Business trip',
      'Hiring',
      'Leave',
      'Cancellation',
    ]) {
      expect(menu.getByText(label)).toBeInTheDocument()
    }
    // the dismissal has one form per type: the menu offers both
    expect(menu.getByText('Dismissal: By agreement of the parties')).toBeInTheDocument()
    expect(menu.getByText('Dismissal: Negative probation result')).toBeInTheDocument()
    // the wording of the catalog, never the key of the kind
    expect(menu.queryByText('hr.orders.kind.leave')).not.toBeInTheDocument()
  })

  it('the bonus and the time kinds open the draft of their kind', async () => {
    fakeServer()
    renderPage('/admin/hr/orders')
    await openMenu()

    fireEvent.click(screen.getByTestId('hr-orders-new-bonus'))
    await waitFor(() =>
      expect(screen.getByTestId('location')).toHaveTextContent('/admin/hr/orders/new?kind=bonus'),
    )
  })

  it('the hiring entry starts the hiring process and opens it', async () => {
    fakeServer()
    renderPage('/admin/hr/orders')
    await openMenu()

    fireEvent.click(screen.getByTestId('hr-orders-new-hiring'))
    await waitFor(() =>
      expect(screen.getByTestId('location')).toHaveTextContent('/admin/hr/hirings/h-1'),
    )
    expect(
      clientMock.post.mock.calls.some((c) => String(c[0]) === '/api/v1/modules/hr/hirings'),
    ).toBe(true)
  })

  it('the leave entry asks for the employee with the picker and opens the Leave tab of the card', async () => {
    fakeServer()
    renderPage('/admin/hr/orders')
    await openMenu()

    fireEvent.click(screen.getByTestId('hr-orders-new-leave'))
    // the picker of the card (T-4741), never a free-text card id
    expect(await screen.findByTestId('hr-new-order-employee')).toBeInTheDocument()
    await chooseEmployee()
    fireEvent.click(screen.getByTestId('hr-new-order-employee-confirm'))

    await waitFor(() =>
      expect(screen.getByTestId('location')).toHaveTextContent('/admin/hr/employees/c-1?tab=leave'),
    )
  })

  it('the dismissal entry opens the dismissal at the form of its type', async () => {
    fakeServer()
    renderPage('/admin/hr/orders')
    await openMenu()

    fireEvent.click(screen.getByTestId('hr-orders-new-dismissal-probation_failed'))
    expect(await screen.findByTestId('hr-new-order-employee')).toBeInTheDocument()
    await chooseEmployee()
    fireEvent.click(screen.getByTestId('hr-new-order-employee-confirm'))

    await waitFor(() =>
      expect(screen.getByTestId('location')).toHaveTextContent(
        '/admin/hr/employees/c-1?tab=dismissal&type=probation_failed',
      ),
    )
  })

  it('the cancellation entry asks for the order to cancel and opens its cancelling section', async () => {
    fakeServer()
    renderPage('/admin/hr/orders')
    await openMenu()

    fireEvent.click(screen.getByTestId('hr-orders-new-cancellation'))
    // the orders of the register that another order may cancel, searched by number
    const dialog = await screen.findByTestId('hr-new-order-cancel')
    expect(await within(dialog).findByText('HR-2026-03-К')).toBeInTheDocument()
    fireEvent.change(document.querySelector('[name="hr-new-order-number"]') as HTMLInputElement, {
      target: { value: 'HR-2026' },
    })
    // the row of the DIALOG is picked (the register shows its own table behind it)
    fireEvent.click(await within(dialog).findByTestId('hr-new-order-cancel-row-o-1'))
    fireEvent.click(screen.getByTestId('hr-new-order-cancel-confirm'))

    await waitFor(() =>
      expect(screen.getByTestId('location')).toHaveTextContent('/admin/hr/orders/o-1?cancel=1'),
    )
  })

  it('the picker of the cancellation offers the closed orders too', async () => {
    fakeServer()
    renderPage('/admin/hr/orders')
    await openMenu()

    fireEvent.click(screen.getByTestId('hr-orders-new-cancellation'))
    const dialog = await screen.findByTestId('hr-new-order-cancel')
    // the rule of the server is `approved printed closed`, so a closed order can be cancelled here
    expect(await within(dialog).findByText('HR-2026-04-К')).toBeInTheDocument()
  })

  it('the picked order is marked in the table of the dialog', async () => {
    fakeServer()
    renderPage('/admin/hr/orders')
    await openMenu()

    fireEvent.click(screen.getByTestId('hr-orders-new-cancellation'))
    const dialog = await screen.findByTestId('hr-new-order-cancel')
    const row = await within(dialog).findByTestId('hr-new-order-cancel-row-o-1')
    fireEvent.click(row)

    // the picked row is marked (the design system gives the table the selected row)
    const marked = within(dialog).getByTestId('hr-new-order-cancel-row-o-1')
    expect(marked.className).toContain('is-selected')
    expect(marked).toHaveAttribute('aria-current', 'true')
  })

  it('the dialog of the order to cancel shows the skeleton while the list loads', async () => {
    fakeServer(REGISTRY, { list: 'pending' })
    renderPage('/admin/hr/orders')
    await openMenu()

    fireEvent.click(screen.getByTestId('hr-orders-new-cancellation'))
    const dialog = await screen.findByTestId('hr-new-order-cancel')
    // the skeleton of the table, not the empty state of a list that is still coming
    await waitFor(() =>
      expect(dialog.querySelectorAll('[data-testid="datatable-skeleton-row"]').length).toBeGreaterThan(0),
    )
    expect(dialog.querySelector('[data-testid="datatable-empty-state"]')).toBeNull()
  })

  it('the dialog of the order to cancel says when the register is cut', async () => {
    fakeServer(REGISTRY, { list: 'truncated' })
    renderPage('/admin/hr/orders')
    await openMenu()

    fireEvent.click(screen.getByTestId('hr-orders-new-cancellation'))
    const dialog = await screen.findByTestId('hr-new-order-cancel')
    // the notice of the cap under the table of the dialog (the register shows its own behind)
    await waitFor(() =>
      expect(within(dialog).getByTestId('list-truncated')).toHaveTextContent(
        'Only the first 500 orders are shown.',
      ),
    )
  })

  it('the menu says it is loading while the registry of the kinds loads', async () => {
    fakeServer(REGISTRY, { kinds: 'pending' })
    renderPage('/admin/hr/orders')

    await screen.findByTestId('hr-orders-new')
    fireEvent.click(screen.getByTestId('hr-orders-new'))
    // the menu does not open empty: it says the kinds are coming
    expect(await screen.findByText('Loading the kinds…')).toBeInTheDocument()
  })

  it('a kind the caller may not create is not shown', async () => {
    fakeServer([
      ...REGISTRY,
      { kind: 'transfer', available: true, start: 'draft', permission: 'HrOrdersWrite' },
    ])
    renderPage('/admin/hr/orders')
    await openMenu()

    expect(screen.queryByTestId('hr-orders-new-transfer')).not.toBeInTheDocument()
    expect(screen.getByTestId('hr-orders-new-bonus')).toBeInTheDocument()
  })

  it('a kind with no start in the web yet shows disabled with the reason', async () => {
    fakeServer([
      ...REGISTRY,
      { kind: 'transfer', available: false, reason: 'not_available_yet', permission: 'HrAccess' },
    ])
    renderPage('/admin/hr/orders')
    await openMenu()

    const entry = screen.getByTestId('hr-orders-new-transfer')
    expect(entry).toHaveAttribute('aria-disabled', 'true')
    expect(entry).toHaveTextContent('Not available yet')
    // a disabled entry chooses nothing
    fireEvent.click(entry)
    expect(screen.getByTestId('location')).toHaveTextContent('/admin/hr/orders')
  })

  it('the error of the registry of the kinds offers a retry that reads the registry again', async () => {
    fakeServer(REGISTRY, { kinds: 'error' })
    renderPage('/admin/hr/orders')

    // the banner of the shared catalog with its retry (the menu is not there while the registry
    // cannot be read)
    const retry = await screen.findByRole('button', { name: /retry/i })
    expect(screen.queryByTestId('hr-orders-new')).not.toBeInTheDocument()

    // the server answers now: the retry reads the registry again and the menu is back
    clientMock.get.mockImplementation(async (path: string) => {
      if (path === KINDS) return { items: REGISTRY }
      return {}
    })
    fireEvent.click(retry)

    expect(await screen.findByTestId('hr-orders-new')).toBeInTheDocument()
  })

  it('a caller without the HR access sees no menu at all', async () => {
    fakeServer()
    const qc = new QueryClient({ defaultOptions: { queries: { retry: false } } })
    render(
      <QueryClientProvider client={qc}>
        <AccessStateProvider
          state={{ status: 'ready', info: { roles: [], platform_tenant: false, permissions: [] } }}
        >
          <MemoryRouter initialEntries={['/admin/hr/orders']}>
            <HrIntlProvider>
              <HrNewOrderMenu onDraft={() => undefined} />
            </HrIntlProvider>
          </MemoryRouter>
        </AccessStateProvider>
      </QueryClientProvider>,
    )
    expect(screen.queryByTestId('hr-orders-new')).not.toBeInTheDocument()
  })
})
