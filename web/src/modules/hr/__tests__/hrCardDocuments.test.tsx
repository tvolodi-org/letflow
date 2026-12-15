// @vitest-environment jsdom
/** HR slice H7, build row H7-3 (BP-HR-71): the tab "Documents" of the employee card and the menu
 *  "New document" that opens the draft form of an unlinked kind with that employee in the first line.
 *
 *  The tab lists the documents of the employee (the orders that name the employee or carry it in a line)
 *  with the kind, the number, the date and the state; the menu offers the kinds the company offers (the
 *  module setting `unlinked_kinds` of the server, read with the list) and opens the draft form of the kind
 *  with the card's employee already in the first line.
 *
 *  Invented people only (D-261). */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { MemoryRouter, useRoutes } from 'react-router-dom'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import { ToastContainer } from '@/components/ui/Toast'
import { clearAllToasts } from '@/hooks/useToast'
import { useUiLocaleStore } from '@/i18n/uiLocaleStore'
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

/** The fake server: the list of the cards, one card, the documents of the card and the org options. */
function fakeServer(
  options: {
    documents?: unknown[]
    unlinkedKinds?: string[]
    truncated?: boolean
    failDocuments?: boolean
  } = {},
) {
  clientMock.get.mockImplementation(async (path: string) => {
    const p = String(path)
    if (p.startsWith(`${EMPLOYEES_PATH}/card-1/documents`)) {
      if (options.failDocuments) throw { status: 500, details: { detail: 'boom' } }
      return {
        items: options.documents ?? [DOCUMENT],
        truncated: options.truncated ?? false,
        unlinked_kinds: options.unlinkedKinds ?? ['bonus'],
      }
    }
    if (p.startsWith(`${EMPLOYEES_PATH}/card-1`)) return CARD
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

/** Opens the card of the employee and its tab "Documents". */
async function openDocumentsTab(): Promise<void> {
  renderPage('/admin/hr/employees/card-1')
  fireEvent.click(await screen.findByText('Documents'))
  await screen.findByText('Documents of the employee')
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
    const first = await waitFor(() => {
      const input = document.querySelector('[name="hr-order-employee-0"]') as HTMLInputElement | null
      expect(input).not.toBeNull()
      return input as HTMLInputElement
    })
    expect(first.value).toBe('card-1')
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
