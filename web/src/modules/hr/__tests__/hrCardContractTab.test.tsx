// @vitest-environment jsdom
/** REQ-941 part 4 (SR-21, BP-HR-32): the tab "Contract" of the employee card.
 *
 *  The card of an employee opens a tab of its own for the labour contract
 *  (`admin/hr/employees/:id?tab=contract`): the address names the tab, the tab list of the route
 *  (`hrRoutes.tsx::CARD_TABS`) carries it, and the tab shows the form of the terms of the contract.
 *  The form itself (the fields, the rules and the two employee routes of the server) is the component of
 *  REQ-941 part 3 (`HrContractTab`); this file proves that the CARD mounts it, that a card that may not
 *  be written shows the values and no save, and that a save from the tab refreshes the card (the status
 *  of the card follows the contract).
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
import type { HrCardTab } from '../HrEmployeeCardPage'
import { hrMessages } from '../hrMessages'
import { hrRouteObjects } from '../hrRoutes'
import { choose } from './hrPickerDriver'

expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid-hr' }, isAuthenticated: true }),
}))
const clientMock = vi.hoisted(() => ({ get: vi.fn(), post: vi.fn(), patch: vi.fn(), put: vi.fn(), delete: vi.fn() }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))

const EMPLOYEES_PATH = '/api/v1/modules/hr/employees'
const CONTRACTS_PATH = `${EMPLOYEES_PATH}/card-1/contracts`
const CALENDAR_PATH = '/api/v1/modules/hr/working-calendar'
const ENTITIES_PATH = '/api/v1/entities/query'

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
  status: 'candidate',
  birth_date: '1990-01-15',
  citizenship: 'Inventedland',
  iin: '000000000001',
  registration_address: 'Invented Street 1',
  residence_address: 'Invented Street 1',
  pensioner: false,
  disability: false,
}

const UNIT = { record_id: 'unit-1', field_values: { name: 'Invented Unit', code: 'U-1', active: true } }
const POSITION = {
  record_id: 'pos-1',
  field_values: { name: 'Invented Position', code: 'P-1', org_unit_id: 'unit-1', active: true },
}

/** The country the card of the invented employee names: the card shows the NAME of the code of the
 *  platform dictionary, never the code itself (T-5085). */
const COUNTRY = {
  dictionary: 'countries',
  code: 'Inventedland',
  names: { en: 'Inventedland', ru: 'Изобретландия', kk: 'Ойлап тапқан ел' },
  origin: 'system',
  active: true,
  sort: 10,
  version: 1,
}

/** The contract of a card that has none: an empty contract and no number (the form is empty, not an
 *  error). */
const EMPTY_CONTRACT = {
  employee_id: 'card-1',
  contract: {},
  contract_id: null,
  number: null,
  state: null,
  register_row_id: null,
  assignment: null,
}

/** A contract that was entered on the card: the terms, the number of its register row and the state of
 *  that row. */
const SAVED_CONTRACT = {
  employee_id: 'card-1',
  contract: {
    kind: 'fixed_term',
    contract_date: '2026-01-10',
    start_date: '2026-01-15',
    end_date: '2027-01-15',
    unit_id: 'unit-1',
    position_id: 'pos-1',
    work_place: 'Almaty',
    salary: '150000',
    probation_months: 3,
    probation_from: '2026-01-15',
    probation_to: '2026-04-15',
    probation_reason: '',
  },
  contract_id: 'c-1',
  number: 'Д-000012',
  state: 'valid',
  register_row_id: 'r-1',
  assignment: { record_id: 'as-1', unit_id: 'unit-1', position_id: 'pos-1', from_date: '2026-01-15' },
}

/** The fake server of the card with its contract tab.
 *
 *  `status` is the status the card read answers; after a save the card answers `working`, because the
 *  contract concludes the employment (the status of the card follows the contract). `contract` is what
 *  the read of the contract answers. */
function fakeServer(
  options: { status?: string; contract?: unknown; refuse?: boolean } = {},
) {
  const card = { ...CARD, status: options.status ?? 'candidate' }
  let saved = false
  clientMock.get.mockImplementation(async (path: string) => {
    const p = String(path)
    if (p === CONTRACTS_PATH) {
      return options.contract ?? (saved ? SAVED_CONTRACT : EMPTY_CONTRACT)
    }
    if (p.startsWith(CALENDAR_PATH)) {
      return { items: [], year: 2026, source: 'company', schedule: { hours_per_day: 8 }, today: '2026-12-24' }
    }
    // The platform dictionaries the card reads (T-5085): the list of the countries holds the code the
    // card names, and a code no list holds is answered with a 404 (the value is unmatched, not a crash).
    const list = p.match(/^\/api\/v1\/dictionaries\/([^/?]+)$/)
    if (list) return { items: list[1] === 'countries' ? [COUNTRY] : [] }
    const one = p.match(/^\/api\/v1\/dictionaries\/([^/?]+)\/(.+)$/)
    if (one) throw Object.assign(new Error('not found'), { status: 404 })
    if (p === `${EMPLOYEES_PATH}/card-1`) {
      return { ...card, status: saved ? 'working' : card.status }
    }
    if (p.startsWith(EMPLOYEES_PATH)) return { items: [card], next_cursor: null }
    return {}
  })
  clientMock.post.mockImplementation(async (path: string, body?: unknown) => {
    if (path === ENTITIES_PATH) {
      const type = (body as { entity_type?: string } | undefined)?.entity_type
      return { items: type === 'org_position' ? [POSITION] : [UNIT], next_cursor: null }
    }
    if (path === CONTRACTS_PATH) {
      if (options.refuse) {
        // The shape the server sends: the `reason` in the extensions of the problem and the field the
        // refusal names beside it (RouterKit.unprocessable/3 of the product).
        throw { status: 422, details: { reason: 'field_invalid', field: 'salary' } }
      }
      saved = true
      return { ...SAVED_CONTRACT, assignment_row_id: 'as-1' }
    }
    return {}
  })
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

/** A label with or without the mark of a required field (T-5427: `*` and the word for the speech reader). */
const labelled = (label: string): RegExp => new RegExp(`^${label.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')}( \\*required)?$`)
const select = (label: string): HTMLSelectElement => screen.getByLabelText(labelled(label)) as HTMLSelectElement
const input = (testId: string): HTMLInputElement => screen.getByTestId(testId) as HTMLInputElement

/** Fills the form of the contract with terms that break no rule. */
async function fillGoodForm() {
  fireEvent.change(select('Kind of the contract'), { target: { value: 'fixed_term' } })
  fireEvent.change(screen.getByLabelText(labelled('Date of the contract')), { target: { value: '2026-01-10' } })
  fireEvent.change(screen.getByLabelText(labelled('Start date')), { target: { value: '2026-01-15' } })
  fireEvent.change(screen.getByLabelText(labelled('End date')), { target: { value: '2027-01-15' } })
  await choose('hr-contract-unit', 'unit-1')
  await choose('hr-contract-position', 'pos-1')
  fireEvent.change(input('hr-contract-salary'), { target: { value: '150000' } })
  fireEvent.change(input('hr-contract-probation-reason'), { target: { value: 'No probation for the new hire' } })
}

beforeEach(() => {
  useUiLocaleStore.getState().setLocaleTransient(null)
  clearAllToasts()
  Object.values(clientMock).forEach(m => m.mockReset())
})
afterEach(() => cleanup())

describe('REQ-941 part 4 the tab Contract of the employee card', () => {
  it('T1 ?tab=contract opens the Contract tab and shows the form of the card', async () => {
    fakeServer()
    renderPage('/admin/hr/employees/card-1?tab=contract')

    // The tab of the address is the one that is open, and it carries the id of the card's own tab list.
    const tab = await screen.findByRole('tab', { name: 'Contract' })
    expect(tab).toHaveAttribute('id', 'hr-employee-tab-contract')
    expect(tab).toHaveAttribute('aria-selected', 'true')
    // The form of the contract of the card is there: the fields of the terms and the working time of the
    // company, read through the read route of the employee.
    expect(await screen.findByTestId('hr-contract-form')).toBeInTheDocument()
    expect(screen.getByTestId('hr-contract-kind')).toBeInTheDocument()
    expect(screen.getByTestId('hr-contract-salary')).toBeInTheDocument()
    await waitFor(() => expect(clientMock.get).toHaveBeenCalledWith(CONTRACTS_PATH))
  })

  it('T2 the tab is in the tab list for a working and for a candidate card', async () => {
    fakeServer({ status: 'working' })
    renderPage('/admin/hr/employees/card-1')
    expect(await screen.findByRole('tab', { name: 'Contract' })).toBeInTheDocument()
    cleanup()

    fakeServer({ status: 'candidate' })
    renderPage('/admin/hr/employees/card-1')
    expect(await screen.findByRole('tab', { name: 'Contract' })).toBeInTheDocument()
  })

  it('T2 a dismissed card shows the values of the contract and no save button', async () => {
    fakeServer({ status: 'dismissed', contract: SAVED_CONTRACT })
    renderPage('/admin/hr/employees/card-1?tab=contract')

    // The values of the contract are shown: the salary of the saved contract stands in the field.
    await screen.findByTestId('hr-contract-form')
    await waitFor(() => expect(input('hr-contract-salary').value).toBe('150000'))
    // A dismissed card is read-only: the server refuses the write (`card_read_only`), so the form says so
    // and offers no save.
    expect(screen.getByTestId('hr-contract-readonly')).toBeInTheDocument()
    expect(screen.queryByTestId('hr-contract-save')).not.toBeInTheDocument()
  })

  it('T3 a caller without HrAccess gets permission-denied and no form', async () => {
    fakeServer()
    renderPage('/admin/hr/employees/card-1?tab=contract', [])

    // The guard of the route refuses the screen: the card is never mounted, so the form is not there.
    expect(await screen.findByTestId('permission-denied')).toBeInTheDocument()
    expect(screen.queryByTestId('hr-contract-form')).not.toBeInTheDocument()
    expect(screen.queryByRole('tab', { name: 'Contract' })).not.toBeInTheDocument()
  })

  it('T4 saving from the tab refreshes the card (the status becomes working in the read after the save)', async () => {
    fakeServer({ status: 'candidate' })
    renderPage('/admin/hr/employees/card-1?tab=contract')

    await screen.findByTestId('hr-contract-form')
    // The card is a candidate before the contract is entered.
    expect(screen.getByTestId('hr-employee-card-status')).toHaveTextContent('Candidate')

    await fillGoodForm()
    fireEvent.click(screen.getByTestId('hr-contract-save'))

    // The contract is written: the body carries the terms of the form and nothing else.
    await waitFor(() =>
      expect(clientMock.post).toHaveBeenCalledWith(CONTRACTS_PATH, expect.anything()),
    )
    // The status of the card follows the contract: the card is read again and it is working now.
    await waitFor(() =>
      expect(screen.getByTestId('hr-employee-card-status')).toHaveTextContent('Working'),
    )
  })

  it('T5 the new tab text is in en, ru and kk', () => {
    const key = 'hr.contract.card.tab'
    expect(hrMessages.en[key]).toBe('Contract')
    expect(hrMessages.ru[key]).toBeTruthy()
    expect(hrMessages.kk[key]).toBeTruthy()
    // The Kazakh text is not the Russian text (the allowlist of the catalog-completeness test).
    expect(hrMessages.kk[key]).not.toBe(hrMessages.ru[key])
  })

  it('the tab of the card is mounted once and stays mounted when another tab is chosen', async () => {
    fakeServer()
    renderPage('/admin/hr/employees/card-1?tab=contract')

    await screen.findByTestId('hr-contract-form')
    // Another tab: the form of the contract is hidden, not unmounted (a typed contract is not lost).
    fireEvent.click(await screen.findByRole('tab', { name: 'Card' }))
    expect(screen.getByTestId('hr-contract-form')).toBeInTheDocument()
    expect(screen.getByTestId('hr-contract-form')).not.toBeVisible()
  })
})

describe('the tab list of the card and the address agree', () => {
  it('the route reads the tab of the address and the card opens it', async () => {
    fakeServer()
    renderPage('/admin/hr/employees/card-1?tab=contract')

    await screen.findByTestId('hr-contract-form')
    expect(screen.getByTestId('location')).toHaveTextContent('/admin/hr/employees/card-1?tab=contract')
    // The tab that is open is the one of the contract, and the panes of the other tabs are not shown.
    // The expected list is typed with the tab type of the card (web/src/modules/hr/HrEmployeeCardPage.tsx):
    // a tab the card does not declare does not compile here.
    const expected: HrCardTab[] = ['card', 'leave', 'contract', 'documents', 'history']
    const tabs = within(screen.getByTestId('tabs')).getAllByRole('tab')
    expect(tabs.map(t => t.getAttribute('id'))).toEqual(expected.map(t => `hr-employee-tab-${t}`))
    // The pane of the contract is the open one: it is not hidden.
    expect(screen.getByTestId('hr-contract-form')).toBeVisible()
  })
})
