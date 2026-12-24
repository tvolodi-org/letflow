// @vitest-environment jsdom
/** HR slice H7, build row H7-3 (BP-HR-71): the tab "Documents" of the employee card and the menu
 *  "New document" that opens the draft form of an unlinked kind with that employee in the first line.
 *
 *  The tab lists the documents of the employee (the orders that name the employee or carry it in a line)
 *  with the kind, the number, the date and the state; the menu offers the kinds the company offers (the
 *  module setting `unlinked_kinds` of the server, read with the list) and opens the draft form of the kind
 *  with the card's employee already in the first line.
 *
 *  T-5096 (REQ-940 part 2): the menu is built from the REGISTRY of the server (the kinds the caller may
 *  create, with the start of each one), never from a constant of the screen: the entries are the kinds of
 *  the company's list whose start is a draft, in the order of the registry. A kind with another start (the
 *  hiring, the leave, the dismissal, the cancellation) is never offered here, even when a tenant stored it
 *  in its list.
 *
 *  Invented people only (D-261). */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { MemoryRouter, useLocation, useRoutes } from 'react-router-dom'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import { ToastContainer } from '@/components/ui/Toast'
import { clearAllToasts } from '@/hooks/useToast'
import { useUiLocaleStore } from '@/i18n/uiLocaleStore'
import { hrMessages } from '../hrMessages'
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
const ORDERS_PATH = '/api/v1/modules/hr/orders'
const KINDS_PATH = '/api/v1/modules/hr/order-kinds'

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
  pensioner: false,
  disability: false,
}

const UNIT = { record_id: 'unit-1', field_values: { name: 'Invented Unit', code: 'U-1' } }
const POSITION = { record_id: 'pos-1', field_values: { name: 'Invented Position', code: 'P-1' } }

/** An invented order of the company: a bonus order that names the employee in its first line. */
const DOCUMENT = {
  record_id: 'order-1',
  kind: 'bonus',
  series: 'k',
  state: 'approved',
  order_date: '2026-12-01',
  number: 'К-000001',
}

/** A draft order: it has no number yet. */
const DRAFT_DOCUMENT = {
  record_id: 'order-2',
  kind: 'bonus',
  series: 'k',
  state: 'draft',
  order_date: '2026-12-02',
}

/** The registry of the kinds the caller may create (T-5096), as the server answers it: the kinds
 *  sorted by their name, each with the start of its kind. The menu of the card is built from it. */
const REGISTRY = [
  { kind: 'business_trip', available: true, start: 'draft', permission: 'HrAccess' },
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
  { kind: 'overtime', available: true, start: 'draft', permission: 'HrAccess' },
  { kind: 'transfer', available: true, start: 'draft', permission: 'HrAccess' },
  { kind: 'weekend_work', available: true, start: 'draft', permission: 'HrAccess' },
]

/** The kinds the company offers under "New document": the five the server stores by default
 *  (`Letflow.Identity.TenantSettings.hr_default_unlinked_kinds/0`), in the stored order. */
const DRAFT_KINDS = ['bonus', 'weekend_work', 'overtime', 'business_trip', 'transfer']

/** The fake server: the list of the cards, one card, the documents of the card, the registry of the
 *  kinds and the org options. */
function fakeServer(
  options: {
    documents?: unknown[]
    unlinkedKinds?: string[]
    truncated?: boolean
    failDocuments?: boolean
    failKinds?: boolean
    cardStatus?: string
  } = {},
) {
  clientMock.get.mockImplementation(async (path: string) => {
    const p = String(path)
    if (p === KINDS_PATH) {
      if (options.failKinds) throw { status: 500, details: { detail: 'boom' } }
      return { items: REGISTRY }
    }
    if (p.startsWith(`${EMPLOYEES_PATH}/card-1/documents`)) {
      if (options.failDocuments) throw { status: 500, details: { detail: 'boom' } }
      return {
        items: options.documents ?? [DOCUMENT],
        truncated: options.truncated ?? false,
        unlinked_kinds: options.unlinkedKinds ?? DRAFT_KINDS,
      }
    }
    if (p.startsWith(`${EMPLOYEES_PATH}/card-1`)) {
      return options.cardStatus ? { ...CARD, status: options.cardStatus } : CARD
    }
    if (p.startsWith(EMPLOYEES_PATH)) return { items: [CARD], next_cursor: null }
    if (p.startsWith(`${ORDERS_PATH}/order-1`)) return DOCUMENT
    if (p.startsWith(ORDERS_PATH)) return { items: [DOCUMENT], truncated: false }
    return {}
  })
  entitiesMock.queryRecords.mockImplementation(async (type: string) => ({
    items: type === 'org_unit' ? [UNIT] : [POSITION],
    next_cursor: null,
  }))
}

function Routes() {
  return useRoutes(hrRouteObjects)
}

/** The address of the screen, so a test reads where a chosen entry went. */
function LocationDisplay() {
  const location = useLocation()
  return <div data-testid="location">{`${location.pathname}${location.search}`}</div>
}

function renderPage(at: string, permissions: readonly string[] = ['HrAccess']) {
  const qc = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  return render(
    <QueryClientProvider client={qc}>
      <AccessStateProvider
        state={{ status: 'ready', info: { roles: [], platform_tenant: false, permissions: [...permissions] } }}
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

/** Opens the card of the employee and its tab "Documents". */
async function openDocumentsTab(): Promise<void> {
  renderPage('/admin/hr/employees/card-1')
  fireEvent.click(await screen.findByText('Documents'))
  await screen.findByText('Documents of the employee')
}

/** The entries of the open menu "New document", in the order of the registry. */
async function menuLabels(): Promise<string[]> {
  fireEvent.click(await screen.findByTestId('hr-employee-documents-new'))
  const menu = await screen.findByTestId('hr-employee-documents-new-menu')
  return within(menu).getAllByRole('menuitem').map(item => item.textContent ?? '')
}

beforeEach(() => {
  clientMock.get.mockReset()
  clientMock.post.mockReset()
  clientMock.patch.mockReset()
  entitiesMock.queryRecords.mockReset()
  useUiLocaleStore.getState().setLocaleTransient(null)
  clearAllToasts()
})
afterEach(() => cleanup())

describe('H7-3 the tab Documents of the employee card', () => {
  it('lists the documents of the employee with the kind, the number, the date and the state', async () => {
    fakeServer({ documents: [DOCUMENT, DRAFT_DOCUMENT] })
    await openDocumentsTab()

    const tab = await screen.findByRole('region', { name: 'Documents of the employee' })
    const table = within(tab).getByTestId('data-table')
    // Both rows are bonus orders: the kind is the name of the catalogue, never the code of the server.
    expect(within(table).getAllByText('Bonus')).toHaveLength(2)
    expect(within(table).getByText('К-000001')).toBeInTheDocument()
    expect(within(table).getByText('2026-12-01')).toBeInTheDocument()
    expect(within(table).getByTestId('hr-employee-document-state-order-1')).toHaveTextContent('Approved')
    // A draft has no number yet: its cell is empty, never a placeholder of a number.
    expect(within(table).queryByText('К-000002')).not.toBeInTheDocument()
    expect(within(table).getByTestId('hr-employee-document-state-order-2')).toHaveTextContent('Draft')
  })

  it('reads the documents of the employee from the route of the card', async () => {
    fakeServer()
    await openDocumentsTab()
    await waitFor(() =>
      expect(clientMock.get).toHaveBeenCalledWith(`${EMPLOYEES_PATH}/card-1/documents`),
    )
  })

  it('opens the order of a row in the order screen', async () => {
    fakeServer()
    await openDocumentsTab()
    fireEvent.click(await screen.findByText('К-000001'))
    // The order screen of slice H2 opens the order the route names.
    expect(await screen.findByTestId('hr-order-number')).toHaveTextContent('К-000001')
  })

  it('offers the kinds the company offers and no button when it offers none', async () => {
    fakeServer({ unlinkedKinds: [] })
    await openDocumentsTab()
    await waitFor(() => expect(clientMock.get).toHaveBeenCalled())
    expect(screen.queryByTestId('hr-employee-documents-new')).not.toBeInTheDocument()
  })

  it('starts the draft of the kind the company offers with the employee of the card in the first line', async () => {
    fakeServer()
    await openDocumentsTab()
    fireEvent.click(await screen.findByTestId('hr-employee-documents-new'))
    fireEvent.click(await screen.findByTestId('hr-employee-documents-new-bonus'))

    // The draft form of slice H2 opens with the employee of the card already in its first line.
    expect(await screen.findByTestId('hr-order-employee-0-chosen')).toBeInTheDocument()
    expect(clientMock.get).toHaveBeenCalledWith('/api/v1/modules/hr/employees/card-1')
  })

  it('says that the employee has no document yet', async () => {
    fakeServer({ documents: [] })
    await openDocumentsTab()
    expect(await screen.findByText('No document yet')).toBeInTheDocument()
  })

  it('says that the documents could not be loaded and offers to read them again', async () => {
    fakeServer({ failDocuments: true })
    await openDocumentsTab()
    expect(await screen.findByText('The documents of this employee could not be loaded.')).toBeInTheDocument()
  })
})

describe('T-5096 the menu "New document" of the card is built from the registry of the kinds', () => {
  it('AC1 five entries, labelled by the catalogue, in the order of the registry', async () => {
    fakeServer()
    await openDocumentsTab()

    // The five kinds the company offers, whose start in the registry is a draft, in the order the
    // registry lists them (the kinds sorted by their name) and labelled by the catalogue.
    expect(await menuLabels()).toEqual([
      'Business trip',
      'Bonus',
      'Overtime',
      'Transfer',
      'Work on a day off',
    ])
    // The menu is built from the registry of the server, not from a constant of the screen.
    expect(clientMock.get).toHaveBeenCalledWith(KINDS_PATH)
  })

  it('AC3 choosing an entry navigates to /admin/hr/orders/new?kind=<kind>&employee=<card id>', async () => {
    fakeServer()
    await openDocumentsTab()
    fireEvent.click(await screen.findByTestId('hr-employee-documents-new'))
    fireEvent.click(await screen.findByTestId('hr-employee-documents-new-overtime'))

    expect(await screen.findByTestId('location')).toHaveTextContent(
      '/admin/hr/orders/new?kind=overtime&employee=card-1',
    )
  })

  it('AC4 hiring and cancellation are in the registry and in a stored list but not in the menu', async () => {
    // A tenant that stored the kinds with another start in its list: the menu still offers the drafts only.
    fakeServer({ unlinkedKinds: [...DRAFT_KINDS, 'hiring', 'cancellation', 'leave', 'dismissal'] })
    await openDocumentsTab()

    const labels = await menuLabels()
    expect(labels).toEqual(['Business trip', 'Bonus', 'Overtime', 'Transfer', 'Work on a day off'])
    // The kinds with another start are in the registry and in the stored list, and in no menu.
    expect(screen.queryByTestId('hr-employee-documents-new-hiring')).not.toBeInTheDocument()
    expect(screen.queryByTestId('hr-employee-documents-new-cancellation')).not.toBeInTheDocument()
    expect(screen.queryByTestId('hr-employee-documents-new-leave')).not.toBeInTheDocument()
    expect(screen.queryByTestId('hr-employee-documents-new-dismissal')).not.toBeInTheDocument()
  })

  it('AC6 empty list: no button; dismissed card: no button; registry read fails: no menu and the one line', async () => {
    // A company whose list of the kinds is empty: no button at all.
    fakeServer({ unlinkedKinds: [] })
    await openDocumentsTab()
    await waitFor(() => expect(clientMock.get).toHaveBeenCalledWith(KINDS_PATH))
    expect(screen.queryByTestId('hr-employee-documents-new')).not.toBeInTheDocument()
    cleanup()

    // A dismissed card is read-only: no button.
    fakeServer({ cardStatus: 'dismissed' })
    await openDocumentsTab()
    await waitFor(() => expect(clientMock.get).toHaveBeenCalledWith(KINDS_PATH))
    expect(screen.queryByTestId('hr-employee-documents-new')).not.toBeInTheDocument()
    cleanup()

    // The registry cannot be read: no menu, and the load error of the system in the section -- a
    // danger banner with the one line and the retry that reads the registry again (rule 3 of the
    // design system: a load error is a banner with a retry).
    fakeServer({ failKinds: true })
    await openDocumentsTab()
    const error = await screen.findByTestId('hr-employee-documents-kinds-error')
    expect(within(error).getByRole('alert')).toHaveAttribute('data-tone', 'danger')
    expect(
      within(error).getByText(
        'The list of the document kinds could not be loaded, so no document can be started from here.',
      ),
    ).toBeInTheDocument()
    expect(screen.queryByTestId('hr-employee-documents-new')).not.toBeInTheDocument()

    // The retry of the banner reads the registry again: the registry answers, and the menu is there.
    fakeServer()
    fireEvent.click(within(error).getByRole('button', { name: 'Try again' }))
    expect(await screen.findByTestId('hr-employee-documents-new')).toBeInTheDocument()
    expect(screen.queryByTestId('hr-employee-documents-kinds-error')).not.toBeInTheDocument()
  })

  it('AC5 a caller without HrAccess gets permission-denied, no menu', async () => {
    fakeServer()
    renderPage('/admin/hr/employees/card-1', [])

    // The route guard refuses the screen: the card is never mounted, so the menu is not there either.
    expect(await screen.findByTestId('permission-denied')).toBeInTheDocument()
    expect(screen.queryByTestId('hr-employee-documents-new')).not.toBeInTheDocument()
  })

  it('AC7 the new text of the failed registry is in en, ru and kk', () => {
    const key = 'hr.employees.documents.kindsError'
    expect(hrMessages.en[key]).toBeTruthy()
    expect(hrMessages.ru[key]).toBeTruthy()
    expect(hrMessages.kk[key]).toBeTruthy()
    // The Kazakh text is not the Russian text (the allowlist of the catalog-completeness test).
    expect(hrMessages.kk[key]).not.toBe(hrMessages.ru[key])
  })
})
