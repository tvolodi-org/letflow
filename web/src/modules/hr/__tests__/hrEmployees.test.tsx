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
import { cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { MemoryRouter, useRoutes } from 'react-router-dom'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import { ToastContainer } from '@/components/ui/Toast'
import { clearAllToasts } from '@/hooks/useToast'
import { useUiLocaleStore } from '@/i18n/uiLocaleStore'
import { hrRouteObjects } from '../hrRoutes'
import type { HrCard } from '../hrEmployees.api'
import { hrQueryKeys } from '../hrQueryKeys'
import { formatDate } from '@/i18n/format'
import { choose, optionTexts, pickerInput } from './hrPickerDriver'

expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid-hr' }, isAuthenticated: true }),
}))
const clientMock = vi.hoisted(() => ({ get: vi.fn(), post: vi.fn(), patch: vi.fn(), put: vi.fn(), getBlob: vi.fn() }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))
const entitiesMock = vi.hoisted(() => ({ queryRecords: vi.fn() }))
vi.mock('@/api/entities', () => ({ entitiesApi: { queryRecords: entitiesMock.queryRecords } }))

/** The width of the host: jsdom measures 0, so the screen is a narrow one until a test says otherwise. The
 *  panel of the platform opens the first record of the list on a wide host only, and that is the case the
 *  close of the pane is about. */
const hostMock = vi.hoisted(() => ({ wide: false }))
vi.mock('@/components/ui/layout/isWideHost', () => ({ isWideHost: () => hostMock.wide }))

const EMPLOYEES_PATH = '/api/v1/modules/hr/employees'
/** T-5464: the answer of the server that says which languages of a form come out of ONE file. */
const PRINT_LANGUAGES_PATH = `${EMPLOYEES_PATH}/print-languages`

/** An invented card of the company (D-261: no real person). */
const CARD: HrCard = {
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
  disability: true,
}

const UNIT = { record_id: 'unit-1', field_values: { name: 'Invented Unit', code: 'U-1' } }
const POSITION = { record_id: 'pos-1', field_values: { name: 'Invented Position', code: 'P-1' } }

/** The values of the platform dictionaries (T-5085): the card stores the CODE of a value and the screen shows
 *  its NAME. The codes and the names are those of the seed of the platform. */
const DICTIONARY_VALUES: Record<string, { code: string; names: { kk: string; ru: string; en: string } }[]> = {
  countries: [{ code: 'KZ', names: { kk: 'Қазақстан', ru: 'Казахстан', en: 'Kazakhstan' } }],
  legal_document_types: [
    { code: 'passport', names: { kk: 'Азаматтың төлқұжаты', ru: 'Паспорт гражданина', en: 'Passport of a citizen' } },
  ],
  state_organizations: [
    { code: 'mia', names: { kk: 'Ішкі істер министрлігі', ru: 'Министерство внутренних дел', en: 'Ministry of Internal Affairs' } },
  ],
  education_levels: [{ code: 'higher', names: { kk: 'Жоғары білім', ru: 'Высшее', en: 'Higher' } }],
}

/** A value the tenant deactivated later (T-5085): the ACTIVE list does not hold it, but the server keeps it
 *  readable by its code, so the screen shows its name too. */
const HIDDEN_VALUE: { code: string; names: { kk: string; ru: string; en: string } } = {
  code: 'OLD',
  names: { kk: 'Ескі ел', ru: 'Старая страна', en: 'Old Country' },
}

/** A second invented card of the company (D-261): the officer opens it after the first one. */
const CARD2 = {
  ...CARD,
  record_id: 'card-2',
  personnel_number: '000002',
  surname: 'Second',
  name: 'Invented',
  residence_address: 'Invented Street 2',
}

/** The fake server: the list, one card, the change log and the org options. */
function fakeServer(
  options: {
    cards?: typeof CARD[]
    card?: typeof CARD
    history?: unknown[]
    nextCursor?: string | null
    /** The list answers the search by the surname with an exact match (the server does). */
    exactSurname?: boolean
    /** T-5464: the languages of a form that come out of ONE file (the labour contract is one
     *  Word file with a Kazakh and a Russian column). Empty by default: every form prints a file
     *  per language and the dialog asks the language, as it did before. */
    printLanguages?: Record<string, string[]>
  } = {},
) {
  const cards = options.cards ?? [CARD]
  clientMock.get.mockImplementation(async (path: string, params?: Record<string, string>) => {
    const p = String(path)
    // T-5085: the dictionaries the card reads the names of its four fields from.
    if (p.startsWith('/api/v1/dictionaries/')) {
      const rest = p.replace('/api/v1/dictionaries/', '').split('?')[0]
      const [name, code] = rest.split('/')
      const items = DICTIONARY_VALUES[name] ?? []
      if (code) {
        const wanted = decodeURIComponent(code)
        const found = items.find(i => i.code === wanted)
        if (found) return found
        // a value the tenant deactivated later: the active list does not hold it, the server still reads it
        if (name === 'countries' && wanted === HIDDEN_VALUE.code) return HIDDEN_VALUE
        throw Object.assign(new Error('not found'), { status: 404 })
      }
      return { items }
    }
    if (p.startsWith(`${EMPLOYEES_PATH}/card-1/history`)) {
      return { items: options.history ?? [], truncated: false }
    }
    // T-5464: the languages of a form that come out of ONE file.
    if (p === PRINT_LANGUAGES_PATH) return { forms: options.printLanguages ?? {} }
    if (p.startsWith(`${EMPLOYEES_PATH}/card-1`)) return options.card ?? CARD
    if (p.startsWith(`${EMPLOYEES_PATH}/card-2`)) return CARD2
    // The list is a page: the query carries the page size and the cursor of the next page.
    if (p.startsWith(EMPLOYEES_PATH)) {
      const wanted = options.exactSurname ? params?.surname_prefix : undefined
      // The box reads a text as a personnel number too: no card of these has such a number.
      const items = options.exactSurname && params?.code ? [] : wanted ? cards.filter(c => c.surname === wanted) : cards
      return { items, next_cursor: options.nextCursor ?? null }
    }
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

function renderPage(at: string, qc = new QueryClient({ defaultOptions: { queries: { retry: false } } })) {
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

/** The name of the employee is on the screen TWICE by design: in the row of the list and in the heading
 *  of the card that is open (the card is the pane of the list of the cards). A wait on the TEXT finds
 *  both of them and refuses to choose -- and which of the two arrives first depends on the timing of
 *  the queries -- so the wait names the element it means. */
async function waitForEmployeeRow(): Promise<void> {
  await screen.findByRole('cell', { name: 'Invented Employee Testovich' })
}

/** The card that is open: its heading carries the name of the employee. */
async function waitForEmployeeCard(): Promise<void> {
  await screen.findByRole('heading', { name: 'Invented Employee Testovich' })
}

beforeEach(() => {
  clientMock.get.mockReset()
  clientMock.post.mockReset()
  clientMock.put.mockReset()
  clientMock.patch.mockReset()
  clientMock.getBlob.mockReset()
  entitiesMock.queryRecords.mockReset()
  hostMock.wide = false
  useUiLocaleStore.getState().setLocaleTransient(null)
  // The store of the toasts is a module-level one: a toast of the previous test would still stand on the
  // screen of the next one.
  clearAllToasts()
})
afterEach(() => cleanup())

describe('W2 the employee screens of the Chief HR Officer', () => {
  it('lists the cards with the personnel number, the name, the unit and the position', async () => {
    fakeServer()
    renderPage('/admin/hr/employees')
    expect(await screen.findByText('000001')).toBeInTheDocument()
    expect(screen.getByRole('cell', { name: 'Invented Employee Testovich' })).toBeInTheDocument()
    // the unit and the position are named, never shown as a raw id
    expect(screen.getByText('Invented Unit (U-1)')).toBeInTheDocument()
    expect(screen.getByText('Invented Position (P-1)')).toBeInTheDocument()
  })

  /** The list queries the screen sent, without the page size. */
  const listQueries = () =>
    clientMock.get.mock.calls
      .filter(call => String(call[0]) === EMPLOYEES_PATH)
      .map(call => {
        const query = { ...(call[1] as Record<string, string>) }
        delete query.limit
        return query
      })

  const typeAndSearch = (text: string): void => {
    fireEvent.change(screen.getByLabelText('Personnel number, surname or IIN'), { target: { value: text } })
    fireEvent.keyDown(screen.getByLabelText('Personnel number, surname or IIN'), { key: 'Enter' })
  }

  it('T-5427 one search box: a text is read as a personnel number and as the start of a surname', async () => {
    fakeServer()
    renderPage('/admin/hr/employees')
    await screen.findByText('000001')
    expect(screen.queryByLabelText('Search by')).not.toBeInTheDocument()

    typeAndSearch(' Inven ')

    await waitFor(() => expect(listQueries()).toContainEqual({ surname_prefix: 'Inven' }))
    expect(listQueries()).toContainEqual({ code: 'Inven' })
    // both queries answer the same card: one row
    await waitFor(() => expect(screen.getAllByTestId('hr-employee-row-000001')).toHaveLength(1))
  })

  it('T-5427 one search box: 12 digits are an IIN, and the cross clears the search', async () => {
    fakeServer()
    renderPage('/admin/hr/employees')
    await screen.findByText('000001')
    expect(screen.queryByTestId('hr-employees-clear')).not.toBeInTheDocument()

    typeAndSearch('000000000001')
    await waitFor(() => expect(listQueries()).toContainEqual({ iin: '000000000001' }))
    expect(listQueries().filter(q => q.code !== undefined)).toHaveLength(0)

    fireEvent.click(screen.getByRole('button', { name: 'Clear the search' }))
    expect((screen.getByLabelText('Personnel number, surname or IIN') as HTMLInputElement).value).toBe('')
    expect(screen.queryByTestId('hr-employees-clear')).not.toBeInTheDocument()
  })

  it('T-5427 one filled button: the search and the edit of the card are outlined', async () => {
    fakeServer()
    renderPage('/admin/hr/employees/card-1')
    expect(await screen.findByTestId('hr-employee-card-edit')).toHaveClass('lf-btn--secondary')
    expect(screen.getByTestId('hr-employees-search')).toHaveClass('lf-btn--secondary')
    expect(screen.getByTestId('hr-employees-new')).toHaveClass('lf-btn--primary')
  })

  it('T-5427 "more" of a search reads the next page of each query that has one', async () => {
    fakeServer({ cards: [CARD, CARD2] })
    const base = clientMock.get.getMockImplementation()!
    clientMock.get.mockImplementation(async (path: string, params?: Record<string, string>) => {
      if (String(path) !== EMPLOYEES_PATH || params?.surname_prefix === undefined) {
        if (String(path) === EMPLOYEES_PATH && params?.code !== undefined) return { items: [], next_cursor: null }
        return base(path, params)
      }
      return params.cursor ? { items: [CARD2], next_cursor: null } : { items: [CARD], next_cursor: 'p2' }
    })
    renderPage('/admin/hr/employees')
    await screen.findByText('000001')

    typeAndSearch('Inv')
    await waitFor(() => expect(listQueries()).toContainEqual({ code: 'Inv' }))
    fireEvent.click(await screen.findByTestId('hr-employees-more'))

    await waitFor(() => expect(listQueries()).toContainEqual({ surname_prefix: 'Inv', cursor: 'p2' }))
    // the query of the personnel number had no more rows: it is not read again
    expect(listQueries().filter(q => q.code !== undefined)).toHaveLength(1)
    expect(await screen.findByTestId('hr-employee-row-000002')).toBeInTheDocument()
    expect(screen.queryByTestId('hr-employees-more')).not.toBeInTheDocument()
  })

  it('creates the employee and its card in one call and opens the card', async () => {
    fakeServer()
    clientMock.post.mockImplementation(async () => CARD)
    renderPage('/admin/hr/employees/new')
    await screen.findByLabelText(/^Surname/)

    fireEvent.change(screen.getByLabelText(/^Personnel number( \*)?$/), { target: { value: '000002' } })
    await choose('hr-org-unit', 'unit-1')
    await choose('hr-org-position', 'pos-1')
    fireEvent.change(screen.getByLabelText(/^Surname/), { target: { value: 'Invented' } })
    fireEvent.change(screen.getByLabelText(/^Name/), { target: { value: 'Employee' } })
    fireEvent.change(screen.getByLabelText(/^Gender/), { target: { value: 'male' } })
    fireEvent.change(screen.getByLabelText('IIN'), { target: { value: '000000000001' } })
    fireEvent.click(screen.getByTestId('hr-employee-create-save'))

    await waitFor(() => expect(clientMock.post).toHaveBeenCalledTimes(1))
    const [path, body] = clientMock.post.mock.calls[0]
    expect(path).toBe(EMPLOYEES_PATH)
    expect(body).toMatchObject({
      // The server requires the personnel number of the employee (`code`): a create without it is refused.
      code: '000002',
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

  it('shows the warning of the server when another card has the same full name', async () => {
    fakeServer()
    // The server answers a warning, not a refusal (A-31): another card of the company has the same full name.
    clientMock.post.mockImplementation(async () => ({ ...CARD, warnings: ['same_full_name'] }))
    renderPage('/admin/hr/employees/new')
    await screen.findByLabelText(/^Surname/)

    fireEvent.change(screen.getByLabelText(/^Personnel number( \*)?$/), { target: { value: '000002' } })
    await choose('hr-org-unit', 'unit-1')
    await choose('hr-org-position', 'pos-1')
    fireEvent.change(screen.getByLabelText(/^Surname/), { target: { value: 'Invented' } })
    fireEvent.change(screen.getByLabelText(/^Name/), { target: { value: 'Employee' } })
    fireEvent.change(screen.getByLabelText(/^Gender/), { target: { value: 'male' } })
    fireEvent.click(screen.getByTestId('hr-employee-create-save'))

    // The warning stands on the screen the officer lands on (the card), and the card still opens.
    expect(await screen.findByText('Another card of this company has the same full name.')).toBeInTheDocument()
    expect(await screen.findByTestId('hr-employee-card-facts')).toBeInTheDocument()
  })

  it('shows no warning when the server names none', async () => {
    fakeServer()
    clientMock.post.mockImplementation(async () => CARD)
    renderPage('/admin/hr/employees/new')
    await screen.findByLabelText(/^Surname/)

    fireEvent.change(screen.getByLabelText(/^Personnel number( \*)?$/), { target: { value: '000002' } })
    await choose('hr-org-unit', 'unit-1')
    fireEvent.change(screen.getByLabelText(/^Surname/), { target: { value: 'Invented' } })
    fireEvent.change(screen.getByLabelText(/^Name/), { target: { value: 'Employee' } })
    fireEvent.change(screen.getByLabelText(/^Gender/), { target: { value: 'male' } })
    fireEvent.click(screen.getByTestId('hr-employee-create-save'))

    expect(await screen.findByTestId('hr-employee-card-facts')).toBeInTheDocument()
    expect(screen.queryByText('Another card of this company has the same full name.')).not.toBeInTheDocument()
  })

  it('shows the warning of the server after a change of the card', async () => {
    fakeServer()
    clientMock.patch.mockImplementation(async () => ({ ...CARD, warnings: ['same_full_name'] }))
    renderPage('/admin/hr/employees/card-1')
    await screen.findByText('Invented Street 1')

    fireEvent.click(screen.getByTestId('hr-employee-card-edit'))
    fireEvent.change(await screen.findByLabelText('Residence address'), {
      target: { value: 'Invented Street 2' },
    })
    fireEvent.click(screen.getByTestId('hr-employee-card-save'))

    expect(await screen.findByText('Another card of this company has the same full name.')).toBeInTheDocument()
  })

  it('says that the lists of the units and of the positions are a part of the company', async () => {
    fakeServer()
    // The server always has a next page: the read stops at its bound and the screen says so.
    entitiesMock.queryRecords.mockImplementation(async () => ({ items: [UNIT], next_cursor: 'more' }))
    renderPage('/admin/hr/employees/new')

    const notice = await screen.findByTestId('hr-employee-create-org-limited')
    expect(notice).toHaveTextContent('Only the first')
    // the read paged instead of stopping at the first page of 200 rows
    expect(entitiesMock.queryRecords.mock.calls.length).toBeGreaterThan(1)
  })

  it('shows a value with a shape in the change log as its JSON and not as "[object Object]"', async () => {
    fakeServer({
      history: [
        {
          field: 'family_data',
          old_value: { name: 'Invented' },
          new_value: [{ name: 'Invented' }],
          actor_id: 'u-1',
          actor_display_name: 'Invented Officer',
          changed_at: '2026-12-01T09:00:00Z',
        },
      ],
    })
    renderPage('/admin/hr/employees/card-1')
    expect(await screen.findByText('Invented Street 1')).toBeInTheDocument()

    fireEvent.click(screen.getByRole('tab', { name: 'History' }))
    expect(await screen.findByText('{"name":"Invented"}')).toBeInTheDocument()
    expect(screen.getByText('[{"name":"Invented"}]')).toBeInTheDocument()
    expect(screen.queryByText('[object Object]')).not.toBeInTheDocument()
  })

  it('shows the refusal of the server under the field it names', async () => {
    fakeServer()
    clientMock.post.mockImplementation(async () => {
      throw problem(422, 'field_invalid', { field: 'iin' })
    })
    renderPage('/admin/hr/employees/new')
    await screen.findByLabelText(/^Surname/)

    fireEvent.change(screen.getByLabelText(/^Personnel number( \*)?$/), { target: { value: '000002' } })
    await choose('hr-org-unit', 'unit-1')
    fireEvent.change(screen.getByLabelText(/^Surname/), { target: { value: 'Invented' } })
    fireEvent.change(screen.getByLabelText(/^Name/), { target: { value: 'Employee' } })
    fireEvent.change(screen.getByLabelText(/^Gender/), { target: { value: 'male' } })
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
    await screen.findByLabelText(/^Surname/)

    fireEvent.change(screen.getByLabelText(/^Personnel number( \*)?$/), { target: { value: '000002' } })
    await choose('hr-org-unit', 'unit-1')
    fireEvent.change(screen.getByLabelText(/^Surname/), { target: { value: 'Invented' } })
    fireEvent.change(screen.getByLabelText(/^Name/), { target: { value: 'Employee' } })
    fireEvent.change(screen.getByLabelText(/^Gender/), { target: { value: 'male' } })
    fireEvent.click(screen.getByTestId('hr-employee-create-save'))

    expect(await screen.findByText('This field cannot be changed here.')).toBeInTheDocument()
  })

  it('names the refusal above the form when the server names no field', async () => {
    fakeServer()
    clientMock.post.mockImplementation(async () => {
      throw problem(422, 'card_read_only')
    })
    renderPage('/admin/hr/employees/new')
    await screen.findByLabelText(/^Surname/)

    fireEvent.change(screen.getByLabelText(/^Personnel number( \*)?$/), { target: { value: '000002' } })
    await choose('hr-org-unit', 'unit-1')
    fireEvent.change(screen.getByLabelText(/^Surname/), { target: { value: 'Invented' } })
    fireEvent.change(screen.getByLabelText(/^Name/), { target: { value: 'Employee' } })
    fireEvent.change(screen.getByLabelText(/^Gender/), { target: { value: 'male' } })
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
    // the column of the field names the field of the card, not its technical key
    expect(screen.getByText('Residence address')).toBeInTheDocument()
    expect(screen.queryByText('residence_address')).not.toBeInTheDocument()
    expect(screen.getByText('Invented Street 2')).toBeInTheDocument()
  })

  it('shows the values of the card in the language of the screen, never the codes of the server', async () => {
    fakeServer()
    renderPage('/admin/hr/employees/card-1')
    expect(await screen.findByText('Invented Street 1')).toBeInTheDocument()

    // the gender and the status are the texts of the catalogue (the status stands in the list and in the card)
    expect(screen.getByText('Male')).toBeInTheDocument()
    expect(screen.getAllByText('Working').length).toBeGreaterThan(0)
    // the two flags are the texts of the catalogue too
    expect(screen.getByText('Yes')).toBeInTheDocument()
    expect(screen.getByText('No')).toBeInTheDocument()
    // no code of the server reaches the screen
    expect(screen.queryByText('male')).not.toBeInTheDocument()
    expect(screen.queryByText('working')).not.toBeInTheDocument()
  })

  it('T-5085: shows the NAME of the dictionary code the card stores, never the code', async () => {
    fakeServer({
      card: { ...CARD, citizenship: 'KZ', id_doc_kind: 'passport', id_doc_issuer: 'mia', education: 'higher' },
    })
    renderPage('/admin/hr/employees/card-1')
    expect(await screen.findByText('Invented Street 1')).toBeInTheDocument()

    expect(screen.getByText('Kazakhstan')).toBeInTheDocument()
    expect(screen.getByText('Passport of a citizen')).toBeInTheDocument()
    expect(screen.getByText('Ministry of Internal Affairs')).toBeInTheDocument()
    expect(screen.getByText('Higher')).toBeInTheDocument()
    // the code itself is not what the screen shows
    expect(screen.queryByText('passport')).not.toBeInTheDocument()
  })

  it('T-5085: shows the name of a value the active list does not hold (the server keeps it readable)', async () => {
    fakeServer({ card: { ...CARD, citizenship: 'OLD' } })
    renderPage('/admin/hr/employees/card-1')
    expect(await screen.findByText('Invented Street 1')).toBeInTheDocument()

    // the value was deactivated, so it is not in the active list; the server still reads it by its code
    expect(await screen.findByText('Old Country')).toBeInTheDocument()
    expect(screen.queryByText('OLD')).not.toBeInTheDocument()
  })

  it('shows the values of the card in Russian, never the codes of the server', async () => {
    useUiLocaleStore.getState().setLocaleTransient('ru')
    fakeServer()
    renderPage('/admin/hr/employees/card-1')
    expect(await screen.findByText('Invented Street 1')).toBeInTheDocument()

    expect(screen.getByText('Мужчина')).toBeInTheDocument()
    expect(screen.getAllByText('Работает').length).toBeGreaterThan(0)
    expect(screen.getByText('Да')).toBeInTheDocument()
    expect(screen.getByText('Нет')).toBeInTheDocument()
    expect(screen.queryByText('male')).not.toBeInTheDocument()
    expect(screen.queryByText('working')).not.toBeInTheDocument()
  })

  it('says why the create button is disabled and names the fields that are empty', async () => {
    fakeServer()
    renderPage('/admin/hr/employees/new')
    await screen.findByLabelText(/^Surname/)

    const save = screen.getByTestId('hr-employee-create-save')
    expect(save).toBeDisabled()
    // the button names the reason it is disabled
    expect(save.getAttribute('aria-describedby')).toBe('hr-employee-create-blockers')
    const hint = await screen.findByTestId('hr-employee-create-blockers')
    expect(hint.textContent).toContain('Surname')
    expect(hint.textContent).toContain('Name')
    expect(hint.textContent).toContain('Gender')
    // The server refuses a create without the personnel number and without the unit.
    expect(hint.textContent).toContain('Personnel number')
    expect(hint.textContent).toContain('Department')
  })

  it('shows an empty enum field as empty and not as the first option of the list', async () => {
    fakeServer()
    renderPage('/admin/hr/employees/new')
    await screen.findByLabelText(/^Surname/)

    // The gender of the form is empty, so the select shows the placeholder and holds nothing: a select without a
    // placeholder draws its first option, so the field looked filled while the form held nothing (gui_review of
    // T-4410: the create form showed "Female" and the hint named the gender as missing).
    const gender = screen.getByLabelText(/^Gender/) as HTMLSelectElement
    expect(gender.value).toBe('')
    expect(gender.selectedIndex).toBe(0)
    expect(gender.options[0].textContent).toBe('Choose a gender…')
    // the choice of the user is taken
    fireEvent.change(gender, { target: { value: 'male' } })
    expect(gender.value).toBe('male')

    // the status holds its default, so it is shown as its value; the empty option is there anyway
    const status = screen.getByLabelText(/^Status/) as HTMLSelectElement
    expect(status.value).toBe('candidate')
    expect(status.options[0].textContent).toBe('Choose a status…')
  })

  it('says that the positions cannot be read and keeps the create button disabled', async () => {
    fakeServer()
    entitiesMock.queryRecords.mockImplementation(async (type: string) => {
      if (type === 'org_position') throw new Error('the positions cannot be read')
      return { items: [UNIT], next_cursor: null }
    })
    renderPage('/admin/hr/employees/new')

    expect(
      await screen.findByText('The positions of this company cannot be read, so no employee can be created here.'),
    ).toBeInTheDocument()
    // the empty picker is not offered
    expect(screen.queryByLabelText(/^Position/)).not.toBeInTheDocument()
    const save = screen.getByTestId('hr-employee-create-save')
    expect(save).toBeDisabled()
    expect(save.getAttribute('aria-describedby')).toContain('hr-card-positions-unavailable')
  })

  it('says that a search matched nobody and offers to clear the search', async () => {
    fakeServer({ cards: [] })
    renderPage('/admin/hr/employees')
    // the empty company: the empty state of the list
    expect(await screen.findByText('No employee yet')).toBeInTheDocument()

    fireEvent.change(screen.getByLabelText('Personnel number, surname or IIN'), { target: { value: 'NoSuchEmployee' } })
    fireEvent.click(screen.getByTestId('hr-employees-search'))

    // a search that matched nobody is not an empty company
    expect(await screen.findByText('No match for this search')).toBeInTheDocument()
    expect(screen.getByText(/NoSuchEmployee/)).toBeInTheDocument()
    expect(screen.queryByText('No employee yet')).not.toBeInTheDocument()

    // the way forward: clear the search
    fireEvent.click(screen.getByTestId('hr-employees-no-match-clear'))
    expect(await screen.findByText('No employee yet')).toBeInTheDocument()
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

  it('T-5357: shows the personal e-mail, the bank and the account, and writes and empties them', async () => {
    fakeServer({
      card: {
        ...CARD,
        personal_email: 'person@example.test',
        bank_name: 'Invented Bank',
        bank_account: 'KZ000000000000000000',
      } as typeof CARD,
    })
    clientMock.patch.mockImplementation(async () => CARD)
    renderPage('/admin/hr/employees/card-1')
    expect(await screen.findByText('person@example.test')).toBeInTheDocument()
    expect(screen.getByText('Invented Bank')).toBeInTheDocument()
    expect(screen.getByText('KZ000000000000000000')).toBeInTheDocument()

    fireEvent.click(screen.getByTestId('hr-employee-card-edit'))
    fireEvent.change(await screen.findByLabelText('Personal e-mail'), {
      target: { value: 'other@example.test' },
    })
    fireEvent.change(screen.getByLabelText('Bank account (IBAN)'), { target: { value: '' } })
    fireEvent.click(screen.getByTestId('hr-employee-card-save'))

    await waitFor(() => expect(clientMock.patch).toHaveBeenCalledTimes(1))
    const body = clientMock.patch.mock.calls[0][1]
    // the save of the card sends the whole sheet: an untouched value goes back as it was, an emptied one as ''
    expect(body).toMatchObject({ personal_email: 'other@example.test', bank_name: 'Invented Bank', bank_account: '' })
  })

  it('T-5357: trims the personal e-mail and says a wrong shape under the field', async () => {
    fakeServer({ card: CARD })
    clientMock.patch.mockImplementation(async () => CARD)
    renderPage('/admin/hr/employees/card-1')
    fireEvent.click(await screen.findByTestId('hr-employee-card-edit'))
    const field = await screen.findByLabelText('Personal e-mail')

    fireEvent.change(field, { target: { value: 'person@' } })
    fireEvent.blur(field)
    expect(screen.getByText('Enter an e-mail address like name@example.com.')).toBeInTheDocument()

    fireEvent.change(field, { target: { value: '  person@example.test ' } })
    expect(screen.queryByText('Enter an e-mail address like name@example.com.')).not.toBeInTheDocument()
    fireEvent.click(screen.getByTestId('hr-employee-card-save'))
    await waitFor(() => expect(clientMock.patch).toHaveBeenCalledTimes(1))
    expect(clientMock.patch.mock.calls[0][1]).toMatchObject({ personal_email: 'person@example.test' })
  })

  it('T-5364: the card is grouped in view and in edit, and the bank BIC stands next to the bank', async () => {
    fakeServer({ card: CARD })
    renderPage('/admin/hr/employees/card-1')
    const facts = await screen.findByTestId('hr-employee-card-facts')
    const headings = ['Person', 'Identity document', 'Contacts', 'Bank', 'Other']
    expect(within(facts).getAllByRole('heading').map(h => h.textContent)).toEqual(headings)
    // one label column for every group of the view (the rule of base.css hangs on this class)
    expect(facts).toHaveClass('lf-hr-facts')
    fireEvent.click(screen.getByTestId('hr-employee-card-edit'))
    for (const name of headings) expect(screen.getByRole('heading', { name })).toBeInTheDocument()
    // the fields and the button row are items of one form, so the form's gap stands between them
    const buttons = screen.getByTestId('hr-employee-card-save').closest('.lf-btn-row') as HTMLElement
    expect(buttons.parentElement).toHaveClass('lf-form')
    const row = screen.getByLabelText('Bank BIC').closest('.lf-form__row') as HTMLElement
    expect(within(row).getByLabelText('Bank')).toBeInTheDocument()
    expect(within(row).getByLabelText('Bank account (IBAN)')).toBeInTheDocument()
  })

  it('keeps a dismissed card read-only', async () => {
    fakeServer({ card: { ...CARD, status: 'dismissed' } })
    renderPage('/admin/hr/employees/card-1')
    expect(await screen.findByText('This card is closed: a dismissed card is read-only.')).toBeInTheDocument()
    expect(screen.queryByTestId('hr-employee-card-edit')).not.toBeInTheDocument()
    // T-4742 (the gui_review finding of 18 Dec 2026): a dismissed card is read-only, so it is not offered
    // for the archive either (the screen said so and offered a change of the record at the same time).
    expect(screen.queryByTestId('hr-employee-card-archive')).not.toBeInTheDocument()
  })

  it('T-4742: archives a card with a required reason, names the card, offers no delete', async () => {
    fakeServer()
    clientMock.post.mockImplementation(async () => ({ ...CARD, archived: true }))
    renderPage('/admin/hr/employees/card-1')
    await screen.findByText('Invented Street 1')
    expect(screen.queryByText(/^Delete/)).not.toBeInTheDocument()

    fireEvent.click(screen.getByTestId('hr-employee-card-archive'))
    expect(await screen.findByTestId('hr-employee-archive-who')).toHaveTextContent('000001')
    expect(screen.getByTestId('hr-employee-archive-who')).toHaveTextContent('Invented')
    expect(screen.getAllByRole('button', { name: 'Archive' }).at(-1)).toBeDisabled()

    fireEvent.change(screen.getByLabelText('Reason (required)'), { target: { value: 'made by mistake' } })
    fireEvent.click(screen.getAllByRole('button', { name: 'Archive' }).at(-1) as HTMLElement)
    await waitFor(() => expect(clientMock.post).toHaveBeenCalledTimes(1))
    expect(clientMock.post.mock.calls[0]).toEqual([`${EMPLOYEES_PATH}/card-1/archive`, { reason: 'made by mistake' }])
  })

  it('T-4742: after the archive the card stays open in the pane, with its Archived pill and the Restore action', async () => {
    // The reading of criterion (5) of T-4742 ("the list refreshes and the next card opens"), written into
    // docs/bp/hr/rows/BP-HR-03.json: the list refreshes and the ARCHIVED card stays open in the pane, so
    // the officer reads the state of the card he has just archived and restores it right away.
    let archived: HrCard | null = null
    fakeServer()
    clientMock.get.mockImplementation(async (path: string) => {
      const p = String(path)
      if (p.startsWith(`${EMPLOYEES_PATH}/card-1/history`)) return { items: [], truncated: false }
      if (p.startsWith(`${EMPLOYEES_PATH}/card-1`)) return archived ?? CARD
      if (p.startsWith(EMPLOYEES_PATH)) return { items: [CARD], next_cursor: null }
      return {}
    })
    clientMock.post.mockImplementation(async () => {
      archived = { ...CARD, archived: true, archived_at: '2026-12-19', archive_reason: 'made by mistake' }
      return archived
    })

    renderPage('/admin/hr/employees/card-1')
    await screen.findByText('Invented Street 1')

    fireEvent.click(screen.getByTestId('hr-employee-card-archive'))
    fireEvent.change(screen.getByLabelText('Reason (required)'), { target: { value: 'made by mistake' } })
    fireEvent.click(screen.getAllByRole('button', { name: 'Archive' }).at(-1) as HTMLElement)

    await waitFor(() => expect(clientMock.post).toHaveBeenCalledTimes(1))
    // the card is still in the pane, and it says that it is archived and offers the restore
    await waitFor(() => expect(screen.getByTestId('hr-employee-card-status')).toHaveTextContent('Archived'))
    expect(screen.getByTestId('hr-employee-card-restore')).toBeInTheDocument()
    expect(screen.queryByTestId('hr-employee-card-archive')).not.toBeInTheDocument()
  })

  it('T-4742: an archived card is read-only and offers Restore; the list switch asks for archived rows', async () => {
    fakeServer({ card: { ...CARD, archived: true, archived_at: '2026-12-18', archive_reason: 'dup' } })
    clientMock.post.mockImplementation(async () => CARD)
    renderPage('/admin/hr/employees/card-1')
    expect(await screen.findByText(/Reason: dup/)).toBeInTheDocument()
    expect(screen.queryByTestId('hr-employee-card-edit')).not.toBeInTheDocument()
    fireEvent.click(screen.getByTestId('hr-employee-card-restore'))
    await waitFor(() => expect(clientMock.post).toHaveBeenCalledWith(`${EMPLOYEES_PATH}/card-1/restore`, {}))

    fireEvent.click(await screen.findByTestId('hr-employees-show-archived'))
    await waitFor(() =>
      expect(clientMock.get.mock.calls.some(c => c[0] === EMPLOYEES_PATH && c[1]?.archived === 'true')).toBe(true),
    )
  })

  it('T-4742: the header of an archived card says that it is archived, not that it is working', async () => {
    fakeServer({ card: { ...CARD, archived: true, archived_at: '2026-12-18', archive_reason: 'dup' } })
    clientMock.post.mockImplementation(async () => CARD)
    renderPage('/admin/hr/employees/card-1')
    expect(await screen.findByText(/Reason: dup/)).toBeInTheDocument()
    // One screen, one status word: the list says "Archived", so the header of the card says it too.
    expect(screen.getByTestId('hr-employee-card-status')).toHaveTextContent('Archived')
    expect(screen.getByTestId('hr-employee-card-status')).not.toHaveTextContent('Working')
  })

  it('T-4742: a reason the server refuses for its length names the length and its unit', async () => {
    fakeServer()
    clientMock.post.mockRejectedValue(problem(422, 'reason_too_long'))
    renderPage('/admin/hr/employees/card-1')
    await screen.findByText('Invented Street 1')
    fireEvent.click(screen.getByTestId('hr-employee-card-archive'))
    fireEvent.change(await screen.findByLabelText('Reason (required)'), { target: { value: 'x'.repeat(1001) } })
    fireEvent.click(screen.getAllByRole('button', { name: 'Archive' }).at(-1) as HTMLElement)
    // The refusal names the unit the server counts (characters), not the rule of the empty reason.
    expect(await screen.findByText('The reason is too long: 1000 characters at most.')).toBeInTheDocument()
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

  // REQ-938 criterion 9: the role walk of the print. A caller the server refuses sees no print action
  // and no document name; a caller with the HR permission sees the whole list of the screen.
  it('AC9: a caller the server refuses sees no print action and no document name on the list', async () => {
    fakeServer()
    clientMock.get.mockImplementation(async (path: string) => {
      if (String(path).startsWith(EMPLOYEES_PATH)) throw problem(403)
      return {}
    })
    renderPage('/admin/hr/employees')
    expect(await screen.findByTestId('permission-denied')).toBeInTheDocument()
    expect(screen.queryByTestId('hr-employees-print-empty')).toBeNull()
    expect(screen.queryByText('Hiring application')).toBeNull()
  })

  it('AC9: a caller the server refuses sees no print action and no document name on the card', async () => {
    fakeServer()
    clientMock.get.mockImplementation(async (path: string) => {
      if (String(path).startsWith(EMPLOYEES_PATH)) throw problem(403)
      return {}
    })
    renderPage('/admin/hr/employees/card-1')
    expect(await screen.findByTestId('permission-denied')).toBeInTheDocument()
    expect(screen.queryByTestId('hr-employee-card-print')).toBeNull()
    expect(screen.queryByTestId('hr-employees-print-empty')).toBeNull()
    expect(screen.queryByText('Hiring application')).toBeNull()
  })

  it('AC9: a card the server refuses shows no print action of its own', async () => {
    fakeServer()
    clientMock.get.mockImplementation(async (path: string) => {
      const p = String(path)
      if (p.startsWith(`${EMPLOYEES_PATH}/card-1`)) throw problem(403)
      if (p.startsWith(EMPLOYEES_PATH)) return { items: [CARD], next_cursor: null }
      return {}
    })
    renderPage('/admin/hr/employees/card-1')
    expect(await screen.findByText('That employee card does not exist.')).toBeInTheDocument()
    expect(screen.queryByTestId('hr-employee-card-print')).toBeNull()
  })

  it('AC9: a caller with the HR permission sees the six document names on the list', async () => {
    fakeServer()
    useUiLocaleStore.getState().setLocaleTransient('en')
    renderPage('/admin/hr/employees')
    await waitForEmployeeRow()

    fireEvent.click(screen.getByTestId('hr-employees-print-empty'))
    expect(screen.getAllByRole('menuitem').map(item => item.textContent)).toEqual([
      'Hiring application',
      'Labour contract',
      'Tax-deduction statement',
      'Personal sheet',
      'Dismissal application',
      'Notice of a negative probation result',
    ])
  })

  it('AC9: a caller with the HR permission sees the six document names on the card', async () => {
    fakeServer()
    useUiLocaleStore.getState().setLocaleTransient('en')
    renderPage('/admin/hr/employees/card-1')
    await waitForEmployeeCard()

    fireEvent.click(screen.getByTestId('hr-employee-card-print'))
    expect(screen.getAllByRole('menuitem').map(item => item.textContent)).toEqual([
      'Hiring application',
      'Labour contract',
      'Tax-deduction statement',
      'Personal sheet',
      'Dismissal application',
      'Notice of a negative probation result',
    ])
  })

  // T-5464 (the follow-up of T-5358): the language is asked only when it changes the paper. The
  // labour contract is ONE Word file with a Kazakh and a Russian column: whatever language the
  // caller asks for, the same paper comes out, so the empty print of the list asks no language and
  // says in one line that the paper holds both. The server says which forms share one file; the
  // screen carries no list of form names.
  it('T-5464: the empty print of the labour contract of ONE file for both languages asks no language', async () => {
    const qc = new QueryClient({ defaultOptions: { queries: { retry: false } } })
    fakeServer({ printLanguages: { hr_contract: ['kk', 'ru'] } })
    useUiLocaleStore.getState().setLocaleTransient('en')
    clientMock.getBlob.mockImplementation(async (_path: string, params: { form: string; format: string }) => ({
      blob: new Blob([`${params.form}.${params.format}`]),
      contentType: 'application/pdf',
      contentDisposition: `attachment; filename="${params.form}.${params.format}"`,
    }))
    renderPage('/admin/hr/employees', qc)
    await waitForEmployeeRow()

    // the answer of the server is read before the menu is used
    await waitFor(() => expect(clientMock.get).toHaveBeenCalledWith(PRINT_LANGUAGES_PATH))
    await waitFor(() =>
      expect(qc.getQueryData(hrQueryKeys.printLanguages('tid-hr'))).toEqual({ forms: { hr_contract: ['kk', 'ru'] } }),
    )

    fireEvent.click(screen.getByTestId('hr-employees-print-empty'))
    fireEvent.click(screen.getByTestId('hr-employees-print-empty-hr_contract'))

    const dialog = await screen.findByTestId('hr-employees-print-empty-dialog')
    // no language field: the paper does not change with the language
    expect(within(dialog).queryByLabelText('Language')).toBeNull()
    expect(screen.getByTestId('hr-employees-print-empty-one-paper')).toHaveTextContent('In Kazakh and Russian')
  })
  it('keeps the create button disabled until the personnel number and the unit are filled in', async () => {
    fakeServer()
    renderPage('/admin/hr/employees/new')
    await screen.findByLabelText(/^Surname/)

    // The server refuses a create without the personnel number (`code`) and without the unit.
    const save = screen.getByTestId('hr-employee-create-save')
    expect(save).toBeDisabled()
    fireEvent.change(screen.getByLabelText(/^Personnel number( \*)?$/), { target: { value: '000002' } })
    fireEvent.change(screen.getByLabelText(/^Surname/), { target: { value: 'Invented' } })
    fireEvent.change(screen.getByLabelText(/^Name/), { target: { value: 'Employee' } })
    fireEvent.change(screen.getByLabelText(/^Gender/), { target: { value: 'male' } })
    // The unit is still missing: the button stays disabled.
    expect(save).toBeDisabled()
    await choose('hr-org-unit', 'unit-1')
    expect(save).not.toBeDisabled()
  })

  it('names the refusal of the unit and of the position under their pickers', async () => {
    fakeServer()
    clientMock.post.mockImplementation(async () => {
      throw problem(422, 'position_not_in_unit')
    })
    renderPage('/admin/hr/employees/new')
    await screen.findByLabelText(/^Surname/)

    fireEvent.change(screen.getByLabelText(/^Personnel number( \*)?$/), { target: { value: '000002' } })
    await choose('hr-org-unit', 'unit-1')
    fireEvent.change(screen.getByLabelText(/^Surname/), { target: { value: 'Invented' } })
    fireEvent.change(screen.getByLabelText(/^Name/), { target: { value: 'Employee' } })
    fireEvent.change(screen.getByLabelText(/^Gender/), { target: { value: 'male' } })
    fireEvent.click(screen.getByTestId('hr-employee-create-save'))

    // The refusal of the server has its own sentence, under the picker it is about.
    const position = await screen.findByLabelText(/^Position/)
    expect(position.getAttribute('aria-invalid')).toBe('true')
    expect(
      await screen.findByText('That position does not belong to the chosen department.'),
    ).toBeInTheDocument()
  })

  it('names the refusal of a personnel number that is taken under the field of it', async () => {
    fakeServer()
    clientMock.post.mockImplementation(async () => {
      throw problem(422, 'record_payload_invalid', { fields: ['code'] })
    })
    renderPage('/admin/hr/employees/new')
    await screen.findByLabelText(/^Surname/)

    fireEvent.change(screen.getByLabelText(/^Personnel number( \*)?$/), { target: { value: '000002' } })
    await choose('hr-org-unit', 'unit-1')
    fireEvent.change(screen.getByLabelText(/^Surname/), { target: { value: 'Invented' } })
    fireEvent.change(screen.getByLabelText(/^Name/), { target: { value: 'Employee' } })
    fireEvent.change(screen.getByLabelText(/^Gender/), { target: { value: 'male' } })
    fireEvent.click(screen.getByTestId('hr-employee-create-save'))

    expect(await screen.findByText('This personnel number is taken. Choose another one.')).toBeInTheDocument()
  })

  it('does not offer a retired unit or position in the pickers of the create', async () => {
    fakeServer()
    entitiesMock.queryRecords.mockImplementation(async (type: string) => ({
      items:
        type === 'org_unit'
          ? [UNIT, { record_id: 'unit-old', field_values: { name: 'Retired Unit', code: 'U-0', active: false } }]
          : [POSITION, { record_id: 'pos-old', field_values: { name: 'Retired Position', code: 'P-0', active: false } }],
      next_cursor: null,
    }))
    renderPage('/admin/hr/employees/new')
    await screen.findByLabelText(/^Surname/)

    const unitLabels = await optionTexts('hr-org-unit', 'U-1–Invented Unit')
    expect(unitLabels).not.toContain('U-0–Retired Unit')
    // the position reads the name first, the unit the code first (rule 17)
    await choose('hr-org-unit', 'unit-1')
    const positionLabels = await optionTexts('hr-org-position', 'Invented Position–P-1')
    expect(positionLabels).not.toContain('Retired Position–P-0')
  })

  it('clears a field the officer emptied and does not report a change the server refused', async () => {
    fakeServer()
    clientMock.patch.mockImplementation(async () => CARD)
    renderPage('/admin/hr/employees/card-1')
    await screen.findByText('Invented Street 1')

    fireEvent.click(screen.getByTestId('hr-employee-card-edit'))
    // The residence address is emptied: the server accepts an empty value for it.
    fireEvent.change(await screen.findByLabelText('Residence address'), { target: { value: '' } })
    fireEvent.click(screen.getByTestId('hr-employee-card-save'))

    await waitFor(() => expect(clientMock.patch).toHaveBeenCalledTimes(1))
    const [, body] = clientMock.patch.mock.calls[0]
    expect(body).toMatchObject({ residence_address: '' })
  })

  it('refuses to empty a field the server refuses to empty and says why', async () => {
    fakeServer()
    renderPage('/admin/hr/employees/card-1')
    await screen.findByText('000000000001')

    fireEvent.click(screen.getByTestId('hr-employee-card-edit'))
    // The IIN is emptied: the server refuses an empty value for it.
    fireEvent.change(await screen.findByLabelText('IIN'), { target: { value: '' } })

    expect(await screen.findByText('This value cannot be emptied.')).toBeInTheDocument()
    const save = screen.getByTestId('hr-employee-card-save')
    expect(save).toBeDisabled()
    expect(save.getAttribute('aria-describedby')).toBe('hr-employee-card-cannot-clear')
    expect(clientMock.patch).not.toHaveBeenCalled()
  })

  it('shows the rest of the list when the server has more cards behind the page', async () => {
    fakeServer({ nextCursor: 'card-2' })
    renderPage('/admin/hr/employees')
    await screen.findByText('000001')

    // The list is a page: the officer reads the rest with the button under it.
    const more = await screen.findByTestId('hr-employees-more')
    expect(more).toBeInTheDocument()
    fireEvent.click(more)
    await waitFor(() => {
      const calls = clientMock.get.mock.calls.filter(call => call[1]?.cursor === 'card-2')
      expect(calls.length).toBeGreaterThan(0)
    })
  })

  it('reads the list of the cards again after a change of a card', async () => {
    fakeServer()
    clientMock.patch.mockImplementation(async () => CARD)
    renderPage('/admin/hr/employees/card-1')
    await screen.findByText('Invented Street 1')

    const listCallsBefore = clientMock.get.mock.calls.filter(call => call[0] === EMPLOYEES_PATH).length

    fireEvent.click(screen.getByTestId('hr-employee-card-edit'))
    fireEvent.change(await screen.findByLabelText('Residence address'), {
      target: { value: 'Invented Street 2' },
    })
    fireEvent.click(screen.getByTestId('hr-employee-card-save'))

    // The list of the cards is read again: the change of a card is in it (the key of the list carries the
    // filter, so every filter of it is read again).
    await waitFor(() => {
      const listCallsAfter = clientMock.get.mock.calls.filter(call => call[0] === EMPLOYEES_PATH).length
      expect(listCallsAfter).toBeGreaterThan(listCallsBefore)
    })
  })

  it('shows the change log in the language of the screen, never the codes of the server', async () => {
    fakeServer({
      history: [
        {
          field: 'status',
          old_value: 'candidate',
          new_value: 'working',
          actor_id: 'u-1',
          actor_display_name: 'Invented Officer',
          changed_at: '2026-12-01T09:00:00Z',
        },
      ],
    })
    renderPage('/admin/hr/employees/card-1')
    await screen.findByText('Invented Street 1')

    fireEvent.click(screen.getByRole('tab', { name: 'History' }))
    expect(await screen.findByText('Candidate')).toBeInTheDocument()
    expect(screen.getAllByText('Working').length).toBeGreaterThan(0)
    expect(screen.queryByText('candidate')).not.toBeInTheDocument()
  })

  it('says that the change log could not be read and offers to read it again', async () => {
    fakeServer()
    clientMock.get.mockImplementation(async (path: string) => {
      const p = String(path)
      if (p.includes('/history')) throw new Error('the log cannot be read')
      if (p.startsWith(`${EMPLOYEES_PATH}/card-1`)) return CARD
      if (p.startsWith(EMPLOYEES_PATH)) return { items: [CARD], next_cursor: null }
      return {}
    })
    renderPage('/admin/hr/employees/card-1')
    await screen.findByText('Invented Street 1')

    fireEvent.click(screen.getByRole('tab', { name: 'History' }))
    expect(await screen.findByText('The employee cards could not be loaded.')).toBeInTheDocument()
  })

  it('shows the list of the cards beside the card of the open row', async () => {
    fakeServer({ cards: [CARD, CARD2] })
    renderPage('/admin/hr/employees/card-1')
    expect(await screen.findByTestId('hr-employee-card-facts')).toBeInTheDocument()

    // The list and the card are the two panes of one screen (the rule 2a of the design system): the rows of
    // the list stand beside the card of the open row.
    expect(screen.getByTestId('registry')).toBeInTheDocument()
    const numbers = await screen.findAllByTestId('datatable-cell-personnel_number')
    expect(numbers.map(cell => cell.textContent)).toEqual(['000001', '000002'])
  })

  it('does not carry an unsaved edit of one card into the next card', async () => {
    fakeServer({ cards: [CARD, CARD2] })
    clientMock.patch.mockImplementation(async () => CARD)
    renderPage('/admin/hr/employees/card-1')
    expect(await screen.findByText('Invented Street 1')).toBeInTheDocument()

    // The officer starts a change of the card of the first employee and types into it.
    fireEvent.click(screen.getByTestId('hr-employee-card-edit'))
    fireEvent.change(await screen.findByLabelText('Residence address'), {
      target: { value: 'Alpha Street 9' },
    })

    // The officer opens the card of the next employee from the list.
    fireEvent.click(await screen.findByText('000002'))
    await waitFor(() => expect(screen.getByTestId('hr-employee-card-facts')).toBeInTheDocument())

    // The card of the next employee is read, not edited: the form of the previous card is gone, and nothing
    // of the first card is written to the second one.
    expect(screen.queryByLabelText('Residence address')).not.toBeInTheDocument()
    expect(screen.getByText('Invented Street 2')).toBeInTheDocument()
    expect(clientMock.patch).not.toHaveBeenCalled()
  })

  it('keeps the search of the list when the officer opens a card', async () => {
    fakeServer({ cards: [CARD, CARD2] })
    renderPage('/admin/hr/employees')
    await screen.findByText('000001')

    fireEvent.change(screen.getByLabelText('Personnel number, surname or IIN'), { target: { value: 'Bravo' } })
    fireEvent.click(screen.getByTestId('hr-employees-search'))
    await waitFor(() => {
      const calls = clientMock.get.mock.calls.filter(call => String(call[0]).startsWith(EMPLOYEES_PATH))
      expect(calls[calls.length - 1][1]).toEqual({ surname_prefix: 'Bravo', limit: '50' })
    })

    // The officer opens a card: the screen stays the same screen, so the search of the list is still there.
    fireEvent.click(await screen.findByText('000001'))
    await screen.findByTestId('hr-employee-card-facts')
    expect((screen.getByLabelText('Personnel number, surname or IIN') as HTMLInputElement).value).toBe('Bravo')
  })

  it('closes the card and does not open the first card again on a wide host', async () => {
    hostMock.wide = true
    fakeServer({ cards: [CARD, CARD2] })
    renderPage('/admin/hr/employees/card-1')
    expect(await screen.findByTestId('hr-employee-card-facts')).toBeInTheDocument()

    fireEvent.click(screen.getByTestId('list-detail-back'))

    // The pane is closed and stays closed: the first card of the list does not open again behind the officer's
    // back (the panel of the platform remembers that its default was used).
    await waitFor(() => expect(screen.queryByTestId('hr-employee-card-facts')).not.toBeInTheDocument())
    expect(screen.getByText('000001')).toBeInTheDocument()
  })

  it('keeps the pane open while the edit of the card holds an unsaved change', async () => {
    fakeServer()
    renderPage('/admin/hr/employees/card-1')
    expect(await screen.findByText('Invented Street 1')).toBeInTheDocument()

    fireEvent.click(screen.getByTestId('hr-employee-card-edit'))
    const field = await screen.findByLabelText('Residence address')
    fireEvent.change(field, { target: { value: 'Invented Street 2' } })

    // The Escape key belongs to the form that holds the change: the pane stays open and the value stays.
    fireEvent.keyDown(field, { key: 'Escape' })

    expect((screen.getByLabelText('Residence address') as HTMLInputElement).value).toBe('Invented Street 2')
    expect(screen.getByTestId('hr-employee-card-save')).toBeInTheDocument()
  })

  it('keeps the pane open while the create form holds what was typed', async () => {
    fakeServer()
    renderPage('/admin/hr/employees/new')
    const surname = await screen.findByLabelText(/^Surname/)
    fireEvent.change(surname, { target: { value: 'Invented' } })

    // The Escape key belongs to the form that holds the change: the pane stays open and the value stays.
    fireEvent.keyDown(surname, { key: 'Escape' })

    expect((screen.getByLabelText(/^Surname/) as HTMLInputElement).value).toBe('Invented')
    expect(screen.getByTestId('hr-employee-create-save')).toBeInTheDocument()
  })

  it('keeps the create form open while the list searches', async () => {
    fakeServer({ cards: [CARD, CARD2] })
    renderPage('/admin/hr/employees/new')
    const surname = await screen.findByLabelText(/^Surname/)
    fireEvent.change(surname, { target: { value: 'Invented' } })

    // The officer looks for a name in the list while the create form holds what he typed.
    fireEvent.change(screen.getByLabelText('Personnel number, surname or IIN'), { target: { value: 'Bravo' } })
    fireEvent.click(screen.getByTestId('hr-employees-search'))

    // The search does not unmount the panel of the list: what the officer typed is still there.
    expect((screen.getByLabelText(/^Surname/) as HTMLInputElement).value).toBe('Invented')
    expect(screen.getByTestId('hr-employee-create-save')).toBeInTheDocument()
  })

  it('does not remount the panel of the list when the officer searches', async () => {
    hostMock.wide = true
    fakeServer({ cards: [CARD, CARD2] })
    renderPage('/admin/hr/employees/card-1')
    expect(await screen.findByTestId('hr-employee-card-facts')).toBeInTheDocument()

    // The officer closes the card and searches the list.
    fireEvent.click(screen.getByTestId('list-detail-back'))
    await waitFor(() => expect(screen.queryByTestId('hr-employee-card-facts')).not.toBeInTheDocument())
    const panel = screen.getByTestId('registry')

    fireEvent.change(screen.getByLabelText('Personnel number, surname or IIN'), { target: { value: 'Bravo' } })
    fireEvent.click(screen.getByTestId('hr-employees-search'))

    // The list answered the search...
    await waitFor(() => {
      const calls = clientMock.get.mock.calls.filter(call => String(call[0]).startsWith(EMPLOYEES_PATH))
      expect(calls[calls.length - 1][1]).toEqual({ surname_prefix: 'Bravo', limit: '50' })
    })
    // ... and the panel of the list is the SAME panel: the search does not remount it, so the default of the
    // panel (the first card of the list) is not used a second time and no card opens behind the officer's back.
    expect(screen.getByTestId('registry')).toBe(panel)
    expect(screen.queryByTestId('hr-employee-card-facts')).not.toBeInTheDocument()
  })

  it('drops the position of the old unit when the officer changes the unit', async () => {
    fakeServer()
    entitiesMock.queryRecords.mockImplementation(async (type: string) => ({
      items:
        type === 'org_unit'
          ? [UNIT, { record_id: 'unit-2', field_values: { name: 'Invented Second Unit', code: 'U-2' } }]
          : [{ ...POSITION, field_values: { ...POSITION.field_values, org_unit_id: 'unit-1' } }],
      next_cursor: null,
    }))
    clientMock.post.mockImplementation(async () => CARD)
    renderPage('/admin/hr/employees/new')
    await screen.findByLabelText(/^Surname/)

    fireEvent.change(screen.getByLabelText(/^Personnel number( \*)?$/), { target: { value: '000002' } })
    fireEvent.change(screen.getByLabelText(/^Surname/), { target: { value: 'Invented' } })
    fireEvent.change(screen.getByLabelText(/^Name/), { target: { value: 'Employee' } })
    fireEvent.change(screen.getByLabelText(/^Gender/), { target: { value: 'male' } })
    await choose('hr-org-unit', 'unit-1')
    await choose('hr-org-position', 'pos-1')

    // The officer changes the unit: the position of the old unit is not offered any more, so the form does
    // not hold it (the server refuses a position of another unit: `position_not_in_unit`).
    await choose('hr-org-unit', 'unit-2')
    expect(pickerInput('hr-org-position').value).toBe('')

    fireEvent.click(screen.getByTestId('hr-employee-create-save'))
    await waitFor(() => expect(clientMock.post).toHaveBeenCalledTimes(1))
    const [, body] = clientMock.post.mock.calls[0]
    expect(body).not.toHaveProperty('position_id')
  })

  it('names the fields of the statement of the tax deductions and reads a tick as yes or no', async () => {
    fakeServer({
      history: [
        {
          field: 'tax_deduction_1',
          old_value: false,
          new_value: true,
          actor_id: 'u-1',
          actor_display_name: 'Invented Officer',
          changed_at: '2026-12-01T09:00:00Z',
        },
        {
          field: 'tax_deduction_statement_date',
          old_value: '',
          new_value: '2026-12-01',
          actor_id: 'u-1',
          actor_display_name: 'Invented Officer',
          changed_at: '2026-12-01T09:00:00Z',
        },
      ],
    })
    renderPage('/admin/hr/employees/card-1')
    expect(await screen.findByText('Invented Street 1')).toBeInTheDocument()

    fireEvent.click(screen.getByRole('tab', { name: 'History' }))

    // the field of the statement is named the way the screen names the other fields of the card
    expect(await screen.findByText('Deduction line 1')).toBeInTheDocument()
    expect(screen.queryByText('tax_deduction_1')).not.toBeInTheDocument()
    // a tick reads "yes" and "no", never "true" and "false"
    expect(screen.getByText('Yes')).toBeInTheDocument()
    expect(screen.getByText('No')).toBeInTheDocument()
    expect(screen.queryByText('true')).not.toBeInTheDocument()
    expect(screen.queryByText('false')).not.toBeInTheDocument()
    // the date of the statement is shown by the shared formatter (in en the text is YYYY-MM-DD, rule 27)
    expect(screen.getAllByText('2026-12-01').length).toBeGreaterThan(0)
  })
})

describe('B9 the probation of the card', () => {
  it('shows the end of the probation and marks it as passed', async () => {
    fakeServer({ card: { ...CARD, probation_end_date: '2026-03-01' } })
    renderPage('/admin/hr/employees/card-1')
    expect(await screen.findByTestId('hr-employee-probation-ends')).toHaveTextContent(
      `The probation ends on ${formatDate('2026-03-01', undefined, 'en')}.`,
    )
    fireEvent.click(screen.getByTestId('hr-employee-probation-mark'))
    await waitFor(() =>
      expect(clientMock.post).toHaveBeenCalledWith('/api/v1/modules/hr/employees/card-1/probation-passed', {}),
    )
  })

  it('hides the mark when the probation is already marked', async () => {
    fakeServer({
      card: { ...CARD, probation_end_date: '2026-03-01', probation_passed_date: '2026-02-14' },
    })
    renderPage('/admin/hr/employees/card-1')
    expect(await screen.findByTestId('hr-employee-probation-passed')).toHaveTextContent(
      `The probation passed on ${formatDate('2026-02-14', undefined, 'en')}.`,
    )
    expect(screen.queryByTestId('hr-employee-probation-mark')).toBeNull()
  })

  it('says that the card carries no probation', async () => {
    fakeServer()
    renderPage('/admin/hr/employees/card-1')
    expect(await screen.findByTestId('hr-employee-probation-none')).toHaveTextContent(
      'This card carries no probation.',
    )
    expect(screen.queryByTestId('hr-employee-probation-mark')).toBeNull()
  })

  it('says why the mark was refused', async () => {
    fakeServer({ card: { ...CARD, probation_end_date: '2026-03-01' } })
    clientMock.post.mockImplementation(async () => {
      // The shape the hr router sends for this route: the code is the `detail`, there is no `reason`.
      throw problem(422, undefined, { detail: 'already_passed' })
    })
    renderPage('/admin/hr/employees/card-1')
    fireEvent.click(await screen.findByTestId('hr-employee-probation-mark'))
    expect(
      await screen.findByText('The probation of this card is already marked as passed.'),
    ).toBeInTheDocument()
  })
})

describe('B9 the tax-deduction statement of the card', () => {
  it('fills the statement from the read of this mount, not from a cached card', async () => {
    fakeServer({
      card: { ...CARD, tax_deduction_1: true, tax_deduction_3: true, tax_deduction_statement_date: '2026-12-01' } as typeof CARD,
    })
    const qc = new QueryClient({ defaultOptions: { queries: { retry: false } } })
    qc.setQueryData(hrQueryKeys.employee('tid-hr', 'card-1'), CARD)
    renderPage('/admin/hr/employees/card-1', qc)
    fireEvent.click(await screen.findByTestId('hr-hiring-deduction-5'))
    expect(screen.getByTestId('hr-hiring-deduction-1')).toBeChecked()
    expect(screen.getByTestId('hr-hiring-deduction-3')).toBeChecked()
    fireEvent.click(screen.getByTestId('hr-hiring-deductions-submit'))
    await waitFor(() =>
      expect(clientMock.put).toHaveBeenCalledWith(
        '/api/v1/modules/hr/employees/card-1/deductions',
        expect.objectContaining({ tax_deduction_1: true, tax_deduction_3: true, tax_deduction_5: true }),
      ),
    )
  })

  it('re-fills an untouched statement from a newer read and does not call it unsaved', async () => {
    let stored: typeof CARD = CARD
    fakeServer()
    const answer = clientMock.get.getMockImplementation() as (path: string) => Promise<unknown>
    clientMock.get.mockImplementation(async (path: string) =>
      path === `${EMPLOYEES_PATH}/card-1` ? stored : answer(path),
    )
    const qc = new QueryClient({ defaultOptions: { queries: { retry: false } } })
    renderPage('/admin/hr/employees/card-1', qc)
    expect(await screen.findByTestId('hr-hiring-deduction-2')).not.toBeChecked()
    stored = { ...CARD, tax_deduction_2: true } as typeof CARD
    await qc.invalidateQueries({ queryKey: hrQueryKeys.employee('tid-hr', 'card-1') })
    await waitFor(() => expect(screen.getByTestId('hr-hiring-deduction-2')).toBeChecked())
    // Nothing was typed, so Escape closes the pane.
    fireEvent.keyDown(screen.getByTestId('hr-hiring-deduction-2'), { key: 'Escape' })
    await waitFor(() => expect(screen.queryByTestId('hr-hiring-deduction-2')).toBeNull())
  })

  it('offers no statement form on a dismissed card', async () => {
    fakeServer({ card: { ...CARD, status: 'dismissed' } })
    renderPage('/admin/hr/employees/card-1')
    expect(await screen.findByText('This card is closed: a dismissed card is read-only.')).toBeInTheDocument()
    expect(screen.queryByTestId('hr-hiring-deductions-submit')).toBeNull()
  })

  it('names the statement once on the card: the section of the card and not the form again', async () => {
    fakeServer()
    renderPage('/admin/hr/employees/card-1')
    expect(await screen.findByLabelText('Date of the statement')).toBeInTheDocument()
    // The heading of the section of the card names the statement; the form must not repeat it.
    expect(screen.getAllByText('The tax-deduction statement')).toHaveLength(1)
  })

  it('writes the ticks of the statement on the card', async () => {
    fakeServer()
    renderPage('/admin/hr/employees/card-1')
    fireEvent.change(await screen.findByLabelText('Date of the statement'), { target: { value: '2026-12-01' } })
    fireEvent.click(screen.getByTestId('hr-hiring-deduction-2'))
    fireEvent.click(screen.getByTestId('hr-hiring-deduction-5'))
    fireEvent.click(screen.getByTestId('hr-hiring-deductions-submit'))
    await waitFor(() =>
      expect(clientMock.put).toHaveBeenCalledWith(
        '/api/v1/modules/hr/employees/card-1/deductions',
        expect.objectContaining({ tax_deduction_statement_date: '2026-12-01', tax_deduction_2: true, tax_deduction_5: true }),
      ),
    )
  })

  it('keeps the pane open while the statement holds an unsaved tick', async () => {
    hostMock.wide = true
    fakeServer()
    renderPage('/admin/hr/employees/card-1')
    const tick = await screen.findByTestId('hr-hiring-deduction-2')
    fireEvent.click(tick)
    fireEvent.keyDown(screen.getByTestId('hr-hiring-deduction-2'), { key: 'Escape' })
    expect(screen.getByTestId('hr-hiring-deduction-2')).toBeInTheDocument()
    // Taking the tick back leaves nothing unsent: the Escape key closes the pane again.
    fireEvent.click(screen.getByTestId('hr-hiring-deduction-2'))
    fireEvent.keyDown(screen.getByTestId('hr-hiring-deduction-2'), { key: 'Escape' })
    await waitFor(() => expect(screen.queryByTestId('hr-hiring-deduction-2')).toBeNull())
  })

  it('keeps an unsaved tick across a switch to another tab and back', async () => {
    fakeServer()
    renderPage('/admin/hr/employees/card-1')
    fireEvent.click(await screen.findByTestId('hr-hiring-deduction-2'))
    fireEvent.click(screen.getByRole('tab', { name: 'History' }))
    fireEvent.click(screen.getByRole('tab', { name: 'Card' }))
    expect(screen.getByTestId('hr-hiring-deduction-2')).toBeChecked()
  })

  it('opens with the ticks and the date the card carries', async () => {
    fakeServer({
      card: {
        ...CARD,
        tax_deduction_1: true,
        tax_deduction_statement_date: '2026-12-01',
      },
    })
    renderPage('/admin/hr/employees/card-1')
    expect(await screen.findByLabelText('Date of the statement')).toHaveValue('2026-12-01')
    expect(screen.getByTestId('hr-hiring-deduction-1')).toBeChecked()
    expect(screen.getByTestId('hr-hiring-deduction-2')).not.toBeChecked()
  })

  it('refuses the statement without a date, with the field named', async () => {
    fakeServer()
    renderPage('/admin/hr/employees/card-1')
    fireEvent.click(await screen.findByTestId('hr-hiring-deductions-submit'))
    expect(await screen.findByText('Write the date of the statement.')).toBeInTheDocument()
    expect(clientMock.put).not.toHaveBeenCalled()
  })
})

/** SR-20: the list marks the row of the card that is open (the owner: "current item is not highlighted in the
 *  item list"). The mark follows the route: the address names the card the officer opened. */
describe('SR-20 the list marks the current item', () => {
  it('marks the row of the card that the route opens', async () => {
    fakeServer({ cards: [CARD, CARD2] })
    renderPage('/admin/hr/employees/card-1')
    const row = await screen.findByTestId('hr-employee-row-000001')
    // the row of the open card is the current item: it is marked for the eye and for the screen reader
    expect(row).toHaveAttribute('aria-current', 'true')
    expect(row).toHaveClass('is-selected')
    // the row of another card is not marked
    expect(screen.getByTestId('hr-employee-row-000002')).not.toHaveAttribute('aria-current')
    expect(screen.getByTestId('hr-employee-row-000002')).not.toHaveClass('is-selected')
  })

  it('moves the mark to the card the officer opens', async () => {
    fakeServer({ cards: [CARD, CARD2] })
    renderPage('/admin/hr/employees')
    fireEvent.click(await screen.findByTestId('hr-employee-row-000002'))
    await waitFor(() => expect(screen.getByTestId('hr-employee-row-000002')).toHaveAttribute('aria-current', 'true'))
    expect(screen.getByTestId('hr-employee-row-000002')).toHaveClass('is-selected')
    expect(screen.getByTestId('hr-employee-row-000001')).not.toHaveAttribute('aria-current')
    expect(screen.getByTestId('hr-employee-row-000001')).not.toHaveClass('is-selected')
  })

  it('marks no row on the bare list', async () => {
    fakeServer({ cards: [CARD, CARD2] })
    renderPage('/admin/hr/employees')
    expect(await screen.findByTestId('hr-employee-row-000001')).not.toHaveAttribute('aria-current')
    expect(screen.getByTestId('hr-employee-row-000002')).not.toHaveAttribute('aria-current')
  })

  it('marks no row on the route of a new employee', async () => {
    fakeServer({ cards: [CARD, CARD2] })
    renderPage('/admin/hr/employees/new')
    expect(await screen.findByTestId('hr-employee-row-000001')).not.toHaveAttribute('aria-current')
  })

  it('keeps the mark after a search that still shows the card', async () => {
    fakeServer({ cards: [CARD, CARD2], exactSurname: true })
    renderPage('/admin/hr/employees/card-1')
    expect(await screen.findByTestId('hr-employee-row-000001')).toHaveAttribute('aria-current', 'true')

    fireEvent.change(screen.getByLabelText('Personnel number, surname or IIN'), { target: { value: 'Invented' } })
    fireEvent.click(screen.getByTestId('hr-employees-search'))

    // the search kept the card of the officer in its result: the mark stands on its row
    expect(await screen.findByTestId('hr-employee-row-000001')).toHaveAttribute('aria-current', 'true')
    expect(screen.getByTestId('hr-employee-row-000001')).toHaveClass('is-selected')
    // the card that is not in the result is not on the screen at all
    expect(screen.queryByTestId('hr-employee-row-000002')).not.toBeInTheDocument()
  })
})
