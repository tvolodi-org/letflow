// @vitest-environment jsdom
/** REQ-941 part 3 (SR-21, BP-HR-32): the labour contract form of the employee card.
 *
 *  One invented person only (D-261): the contract of one card is read, shown, filled and written. The
 *  rules of the form are checked on the client (the rules of the hiring form), the refusals of the
 *  server are shown one by one, and the texts of the three languages are there.
 *
 *  The component is mounted NOWHERE yet: the tab of the card is the next slice (REQ-941 part 4), so the
 *  form is driven here as the component itself, the way the card will drive it.
 */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { act, cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { MemoryRouter } from 'react-router-dom'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import { ToastContainer } from '@/components/ui/Toast'
import { useUiLocaleStore } from '@/i18n/uiLocaleStore'
import { clearAllToasts } from '@/hooks/useToast'
import { HrContractTab } from '../HrContractTab'
import { HrIntlProvider, hrMessages } from '../hrMessages'
import { hrQueryKeys } from '../hrQueryKeys'
import { choose, pickerInput } from './hrPickerDriver'

expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid-hr' }, isAuthenticated: true }),
}))
const clientMock = vi.hoisted(() => ({ get: vi.fn(), post: vi.fn(), patch: vi.fn(), put: vi.fn(), delete: vi.fn() }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))

const CONTRACTS = '/api/v1/modules/hr/employees/card-1/contracts'
const CONTRACTS_2 = '/api/v1/modules/hr/employees/card-2/contracts'
const CALENDAR = '/api/v1/modules/hr/working-calendar'
const ENTITIES = '/api/v1/entities/query'

const UNIT = { record_id: 'u-1', field_values: { code: 'HR', name: 'Human resources', active: true } }
const POSITION = {
  record_id: 'p-1',
  field_values: { code: 'HR-SPEC', name: 'HR specialist', org_unit_id: 'u-1', active: true },
}
/** A unit and a position that were retired after the contract named them: the card still names them. */
const RETIRED_UNIT = { record_id: 'u-9', field_values: { code: 'OLD', name: 'Old unit', active: false } }
const RETIRED_POSITION = {
  record_id: 'p-9',
  field_values: { code: 'OLD-SPEC', name: 'Old position', org_unit_id: 'u-9', active: false },
}

/** The contract of a card that has none: an empty contract and no number (the form is empty, not an
 *  error). */
const EMPTY_CONTRACT = {
  employee_id: 'emp-1',
  contract: {},
  contract_id: null,
  number: null,
  state: null,
  register_row_id: null,
  assignment: null,
}

/** A contract that was saved: the terms, the number of its register row and the state of that row. */
const SAVED_CONTRACT = {
  employee_id: 'emp-1',
  contract: {
    kind: 'fixed_term',
    contract_date: '2026-01-10',
    start_date: '2026-01-15',
    end_date: '2027-01-15',
    unit_id: 'u-1',
    position_id: 'p-1',
    work_place: 'Almaty',
    conclusion_place: 'Astana',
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
  assignment: { record_id: 'as-1', unit_id: 'u-1', position_id: 'p-1', from_date: '2026-01-15' },
}

/** The fake server of the tab: the contract of the card, the working calendar and the org options.
 *  The save answers the summary of the contract and the read answers it afterwards: the server keeps
 *  what it was given.
 *
 *  `units` and `positions` name the org options the read answers (a retired one is offered with
 *  `active: false`); `cards` names the contract of every card the fake server answers. */
function fakeServer(
  contract: Record<string, unknown> = EMPTY_CONTRACT,
  options: {
    units?: unknown[]
    positions?: unknown[]
    cards?: Record<string, Record<string, unknown>>
    truncated?: boolean
  } = {},
) {
  const units = options.units ?? [UNIT]
  const positions = options.positions ?? [POSITION]
  const cards: Record<string, Record<string, unknown>> = { 'card-1': contract, ...(options.cards ?? {}) }
  /** The pages the read of the org options has already answered (a cursor that never ends). */
  const pages: Record<string, number> = {}
  clientMock.get.mockImplementation(async (path: string) => {
    const card = Object.keys(cards).find(id => path === `/api/v1/modules/hr/employees/${id}/contracts`)
    if (card) return cards[card]
    if (path === CALENDAR) {
      return { items: [], year: 2026, source: 'company', schedule: { hours_per_day: 8 }, today: '2026-12-24' }
    }
    return {}
  })
  clientMock.post.mockImplementation(async (path: string, body?: unknown) => {
    if (path === ENTITIES) {
      const type = (body as { entity_type?: string } | undefined)?.entity_type
      const items = type === 'org_unit' ? units : positions
      if (!options.truncated) return { items, next_cursor: null }
      // The read of the org options pages: a `next_cursor` that never ends makes the hook say that the
      // list it shows is a part of the list of the company.
      const seen = (pages[type ?? ''] ?? 0) + 1
      pages[type ?? ''] = seen
      return { items: seen === 1 ? items : [], next_cursor: 'more' }
    }
    if (path === CONTRACTS || path === CONTRACTS_2) {
      const sent = (body ?? {}) as Record<string, unknown>
      const saved = { ...SAVED_CONTRACT, contract: { ...SAVED_CONTRACT.contract, ...sent } }
      const id = path === CONTRACTS ? 'card-1' : 'card-2'
      cards[id] = saved
      return { ...saved, assignment_row_id: 'as-1' }
    }
    return {}
  })
}

function wrap(node: React.ReactElement, locale?: 'en' | 'ru' | 'kk', client?: QueryClient) {
  const queryClient = client ?? new QueryClient({ defaultOptions: { queries: { retry: false } } })
  const tree = (inner: React.ReactElement) => (
    <QueryClientProvider client={queryClient}>
      <AccessStateProvider
        state={{ status: 'ready', info: { roles: [], platform_tenant: false, permissions: ['HrAccess'] } } as never}
      >
        <MemoryRouter>
          <HrIntlProvider locale={locale}>{inner}</HrIntlProvider>
        </MemoryRouter>
        <ToastContainer />
      </AccessStateProvider>
    </QueryClientProvider>
  )
  const result = render(tree(node))
  return {
    ...result,
    queryClient,
    /** The same tree with another node: the card of the list-detail changes under the tab. */
    rerenderWith: (inner: React.ReactElement) => result.rerender(tree(inner)),
  }
}

/** A label with or without the mark of a required field (T-5427: `*` and the word for the speech reader). */
const labelled = (label: string): RegExp => new RegExp(`^${label.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')}( \\*required)?$`)
const select = (label: string): HTMLSelectElement => screen.getByLabelText(labelled(label)) as HTMLSelectElement
const input = (testId: string): HTMLInputElement => screen.getByTestId(testId) as HTMLInputElement

/** The screen carries what the test waits for: the promise of the screen, not a poll of the clock.
 *
 *  `waitFor` polls the screen with real timers (a 50 ms tick and a 1000 ms budget for every wait),
 *  and a loaded runner delays every tick: the polls of the test of the probation dates ate the
 *  whole budget of the test (the red of 24 Dec 2026: 5130 ms of a 5000 ms budget, while the tests
 *  around it took 97-177 ms). This gives the event loop the turns the read of the server needs and
 *  stops the moment the screen carries the value; a read that never arrives is refused at once,
 *  with the number of the turns it took. */
async function whenCarries(testId: string, wanted: string): Promise<void> {
  for (let turn = 0; turn < 10; turn += 1) {
    const field = document.querySelector<HTMLInputElement>(`[data-testid="${testId}"]`)
    if (field?.value === wanted) return
    // One turn of the event loop: the read of the server answers and react-query hands it to the
    // screen (the hand-over is a timer of its own).
    await act(async () => {
      await new Promise(resolve => setTimeout(resolve, 0))
    })
  }
  throw new Error(`the field ${testId} does not carry "${wanted}" after 10 turns of the event loop`)
}

/** The picker of a field: the field carries the testid, the picker is inside it (the labels of the form
 *  are translated, the testids are not). */
const picker = (testId: string): HTMLSelectElement =>
  within(screen.getByTestId(testId)).getByRole('combobox') as HTMLSelectElement

/** The signers of the employee's company: a director (the default) and a deputy (invented). */
const SIGNER_CHOICES = {
  company_id: 'le-1',
  default_id: 's-1',
  main_id: 's-1',
  items: [
    { record_id: 's-1', name: 'Invented Director', title: 'Director', valid_from: '2026-01-01', expired: false },
    { record_id: 's-2', name: 'Invented Deputy', title: 'Deputy', valid_from: '2026-01-01', expired: false },
  ],
}
const chooseDeputy = async () => {
  await screen.findByRole('option', { name: /Invented Deputy/ })
  fireEvent.change(document.querySelector('select[name="hr-signer"]')!, { target: { value: 's-2' } })
}

/** The fake server of the tab that answers the signers of the company as well. */
function fakeServerWithSigners(contract: Record<string, unknown> = EMPTY_CONTRACT) {
  fakeServer(contract)
  const served = clientMock.get.getMockImplementation()!
  clientMock.get.mockImplementation(async (path: string) =>
    path === '/api/v1/modules/hr/signers' ? SIGNER_CHOICES : served(path),
  )
}

/** Fills the form with a contract that breaks no rule. */
async function fillGoodForm(kind = 'fixed_term', endDate: string | null = '2027-01-15') {
  fireEvent.change(select('Kind of the contract'), { target: { value: kind } })
  fireEvent.change(screen.getByLabelText(labelled('Date of the contract')), { target: { value: '2026-01-10' } })
  fireEvent.change(screen.getByLabelText(labelled('Start date')), { target: { value: '2026-01-15' } })
  if (kind === 'fixed_term' && endDate !== null) {
    fireEvent.change(screen.getByLabelText(labelled('End date')), { target: { value: endDate } })
  }
  await choose('hr-contract-unit', 'u-1')
  await choose('hr-contract-position', 'p-1')
  fireEvent.change(input('hr-contract-salary'), { target: { value: '150000' } })
  fireEvent.change(input('hr-contract-probation-reason'), { target: { value: 'No probation for the new hire' } })
}

/** The body of the last save. */
function lastBody(): Record<string, unknown> {
  const calls = clientMock.post.mock.calls.filter(call => call[0] === CONTRACTS)
  return calls[calls.length - 1][1] as Record<string, unknown>
}

beforeEach(() => {
  useUiLocaleStore.setState({ locale: 'en' } as never)
  clearAllToasts()
  Object.values(clientMock).forEach(m => m.mockReset())
})
afterEach(() => cleanup())

describe('the labour contract form of the employee card (REQ-941 part 3)', () => {
  it('C1 an empty contract is an empty form: no number, and the working time of the calendar', async () => {
    fakeServer(EMPTY_CONTRACT)
    wrap(<HrContractTab cardId="card-1" />)

    await screen.findByTestId('hr-contract-form')
    // the rows of the form stand apart: the form carries the normal gap of a form
    expect(screen.getByTestId('hr-contract-form')).toHaveClass('lf-form')
    expect(select('Kind of the contract').value).toBe('')
    expect(input('hr-contract-salary').value).toBe('')
    expect(input('hr-contract-work-place').value).toBe('')
    expect(screen.getByTestId('hr-contract-number')).toHaveTextContent('no number yet')
    expect(await screen.findByTestId('hr-contract-working-time')).toHaveTextContent('8 hours a day')
    // Every field of the form carries its own testid.
    for (const field of [
      'hr-contract-kind',
      'hr-contract-contract-date',
      'hr-contract-start-date',
      'hr-contract-unit',
      'hr-contract-position',
      'hr-contract-salary',
      'hr-contract-probation-months',
      'hr-contract-probation-reason',
      'hr-contract-work-place',
      'hr-contract-conclusion-place',
      'hr-contract-term',
      'hr-contract-working-time',
      'hr-contract-number',
      'hr-contract-state',
    ]) {
      expect(screen.getByTestId(field)).toBeInTheDocument()
    }
  })

  it('C2 a saved contract shows its fields, its number and the state of its register row', async () => {
    fakeServer(SAVED_CONTRACT)
    wrap(<HrContractTab cardId="card-1" />)

    await waitFor(() => expect(select('Kind of the contract').value).toBe('fixed_term'))
    expect(input('hr-contract-salary').value).toBe('150000')
    expect(input('hr-contract-work-place').value).toBe('Almaty')
    expect(screen.getByTestId('hr-contract-number')).toHaveTextContent('Д-000012')
    expect(screen.getByTestId('hr-contract-state')).toHaveTextContent('Valid')
    // The state is a STATUS: a word and a glyph (a pill), never colour alone.
    const pill = screen.getByTestId('hr-contract-state-pill')
    expect(pill).toHaveTextContent('Valid')
    expect(pill).toHaveAttribute('data-glyph')
    expect(pill).toHaveAttribute('data-tone', 'success')
    // The term is shown and never typed: a year between the two dates.
    expect(screen.getByTestId('hr-contract-term')).toHaveTextContent('1 year')
  })

  it('C2 a unit and a position that were retired after the contract named them are still shown', async () => {
    fakeServer(
      {
        ...SAVED_CONTRACT,
        contract: { ...SAVED_CONTRACT.contract, unit_id: 'u-9', position_id: 'p-9' },
      },
      { units: [UNIT, RETIRED_UNIT], positions: [POSITION, RETIRED_POSITION] },
    )
    wrap(<HrContractTab cardId="card-1" />)

    // The pickers name the retired unit and the retired position: the contract of the card names them.
    await waitFor(() => expect(pickerInput('hr-contract-unit').value).toBe('OLD – Old unit'))
    expect(pickerInput('hr-contract-position').value).toBe('Old position – OLD-SPEC')
  })

  it('C2 the term of the contract is the period between the two dates', async () => {
    // A start on the last day of a short month: the days of the term are never negative.
    fakeServer({
      ...SAVED_CONTRACT,
      contract: { ...SAVED_CONTRACT.contract, start_date: '2026-01-31', end_date: '2026-03-01' },
    })
    wrap(<HrContractTab cardId="card-1" />)
    await waitFor(() => expect(screen.getByTestId('hr-contract-term')).toHaveTextContent('1 month'))
    // 2026-01-31 plus one month is 2026-02-28 (the last day of February): the rest is one day.
    expect(screen.getByTestId('hr-contract-term')).toHaveTextContent('1 month 1 day')
    cleanup()

    // An end before the start is not a period: the line stays empty.
    fakeServer({
      ...SAVED_CONTRACT,
      contract: { ...SAVED_CONTRACT.contract, start_date: '2026-01-15', end_date: '2026-01-01' },
    })
    wrap(<HrContractTab cardId="card-1" />)
    await waitFor(() => expect(input('hr-contract-salary').value).toBe('150000'))
    expect(screen.getByTestId('hr-contract-term')).not.toHaveTextContent('month')
    expect(screen.getByTestId('hr-contract-term')).not.toHaveTextContent('year')
  })

  it('C2 the probation dates of a contract read from the server are not overwritten by the start date', async () => {
    // A contract whose probation was corrected by hand: the start of the probation is not the start date
    // and the end of it is not the proposal of the system.
    fakeServer({
      ...SAVED_CONTRACT,
      contract: {
        ...SAVED_CONTRACT.contract,
        start_date: '2026-01-15',
        probation_from: '2026-02-01',
        probation_to: '2026-04-01',
      },
    })
    // The read of the contract: the test waits for the screen to carry the answer of the server,
    // not for a poll of the clock (see `whenCarries`).
    wrap(<HrContractTab cardId="card-1" />)
    await whenCarries('hr-contract-salary', '150000')
    expect(screen.getByLabelText(labelled('Probation from'))).toHaveValue('2026-02-01')
    expect(screen.getByLabelText(labelled('Probation to'))).toHaveValue('2026-04-01')

    // The start date of the contract changes: the stored probation dates stay as they are. The
    // change is drawn before the next line (a `fireEvent` acts), so the test reads the screen
    // without polling it.
    fireEvent.change(screen.getByLabelText(labelled('Start date')), { target: { value: '2026-02-15' } })
    expect(screen.getByLabelText(labelled('Start date'))).toHaveValue('2026-02-15')
    expect(screen.getByLabelText(labelled('Probation from'))).toHaveValue('2026-02-01')
    expect(screen.getByLabelText(labelled('Probation to'))).toHaveValue('2026-04-01')
  })

  it('C4 a save invalidates the contract of the card and the card itself', async () => {
    fakeServer(EMPTY_CONTRACT)
    const client = new QueryClient({ defaultOptions: { queries: { retry: false } } })
    const invalidated: unknown[] = []
    const original = client.invalidateQueries.bind(client)
    client.invalidateQueries = ((filters: unknown) => {
      invalidated.push(filters)
      return original(filters as never)
    }) as typeof client.invalidateQueries
    wrap(<HrContractTab cardId="card-1" />, undefined, client)
    await screen.findByTestId('hr-contract-form')

    await fillGoodForm()
    fireEvent.change(input('hr-contract-probation-months'), { target: { value: '3' } })
    fireEvent.change(screen.getByLabelText(labelled('Probation from')), { target: { value: '2026-01-15' } })
    fireEvent.click(screen.getByTestId('hr-contract-save'))
    await waitFor(() => expect(clientMock.post).toHaveBeenCalledWith(CONTRACTS, expect.anything()))

    // The status of the card follows the contract: both keys are invalidated.
    expect(invalidated).toContainEqual({ queryKey: hrQueryKeys.employeeContract('tid-hr', 'card-1') })
    expect(invalidated).toContainEqual({ queryKey: hrQueryKeys.employee('tid-hr', 'card-1') })
  })

  it('C3b the place of the conclusion is shown, typed and sent with the save', async () => {
    fakeServer(SAVED_CONTRACT)
    wrap(<HrContractTab cardId="card-1" />)
    await waitFor(() => expect(input('hr-contract-conclusion-place').value).toBe('Astana'))

    fireEvent.change(input('hr-contract-conclusion-place'), { target: { value: 'Shymkent' } })
    fireEvent.click(screen.getByTestId('hr-contract-save'))
    await waitFor(() => expect(clientMock.post).toHaveBeenCalledWith(CONTRACTS, expect.anything()))
    expect(lastBody().conclusion_place).toBe('Shymkent')
  })

  it('C4 a card that changes starts the form again', async () => {
    fakeServer(SAVED_CONTRACT, {
      cards: {
        'card-2': {
          ...SAVED_CONTRACT,
          employee_id: 'emp-2',
          contract: { ...SAVED_CONTRACT.contract, salary: '99000' },
        },
      },
    })
    const { rerenderWith } = wrap(<HrContractTab cardId="card-1" />)
    await waitFor(() => expect(input('hr-contract-salary').value).toBe('150000'))

    // The officer types on the first card...
    fireEvent.change(input('hr-contract-salary'), { target: { value: '123' } })
    await waitFor(() => expect(input('hr-contract-salary').value).toBe('123'))

    // ...and the card of the list-detail changes under the tab: the terms of the first card never
    // reach the contract of the second one.
    rerenderWith(<HrContractTab cardId="card-2" />)
    await waitFor(() => expect(input('hr-contract-salary').value).toBe('99000'))
    expect(input('hr-contract-salary').value).toBe('99000')
  })

  it('C1 the list of the units and the positions is cut: the form says so', async () => {
    fakeServer(EMPTY_CONTRACT, { truncated: true })
    wrap(<HrContractTab cardId="card-1" />)

    await screen.findByTestId('hr-contract-form')
    expect(await screen.findByTestId('hr-contract-org-limited')).toHaveTextContent(
      'Only the first 1 departments and 1 positions of the company are listed here.',
    )
  })

  it('C5 a refusal that names the work place stands under that field', async () => {
    fakeServer(EMPTY_CONTRACT)
    clientMock.post.mockImplementation(async (path: string, body?: unknown) => {
      if (path === ENTITIES) {
        const type = (body as { entity_type?: string } | undefined)?.entity_type
        return { items: type === 'org_unit' ? [UNIT] : [POSITION], next_cursor: null }
      }
      throw { status: 422, details: { reason: 'field_invalid', field: 'work_place' } }
    })
    wrap(<HrContractTab cardId="card-1" />)
    await screen.findByTestId('hr-contract-form')

    await fillGoodForm()
    fireEvent.change(input('hr-contract-probation-months'), { target: { value: '3' } })
    fireEvent.change(screen.getByLabelText(labelled('Probation from')), { target: { value: '2026-01-15' } })
    fireEvent.click(screen.getByTestId('hr-contract-save'))

    const message = 'The server refused the value of Work place.'
    expect(await screen.findByText(message)).toBeInTheDocument()
    const place = input('hr-contract-work-place')
    const errorId = place.getAttribute('aria-describedby')
    expect(errorId).toBeTruthy()
    expect(document.getElementById(errorId!)).toHaveTextContent(message)
  })

  it('C5b a read that fails behind a form on the screen keeps the form', async () => {
    fakeServer(SAVED_CONTRACT)
    const { queryClient } = wrap(<HrContractTab cardId="card-1" />)
    await waitFor(() => expect(input('hr-contract-salary').value).toBe('150000'))

    // The read behind the form fails: the officer keeps what is on the screen.
    clientMock.get.mockImplementation(async (path: string) => {
      if (path === CONTRACTS) throw { status: 500, details: {} }
      if (path === CALENDAR) {
        return { items: [], year: 2026, source: 'company', schedule: { hours_per_day: 8 }, today: '2026-12-24' }
      }
      return {}
    })
    await queryClient.invalidateQueries({ queryKey: hrQueryKeys.employeeContract('tid-hr', 'card-1') })

    // The read really failed behind the form (the test is not vacuous).
    await waitFor(() =>
      expect(queryClient.getQueryState(hrQueryKeys.employeeContract('tid-hr', 'card-1'))?.status).toBe('error'),
    )
    // The form stays on the screen with what it shows; the load error does not replace it.
    await waitFor(() => expect(input('hr-contract-salary').value).toBe('150000'))
    expect(screen.getByTestId('hr-contract-form')).toBeInTheDocument()
    expect(screen.queryByTestId('hr-contract-tab')).not.toBeInTheDocument()
  })

  it('C3 the rules of the form are checked on the client and nothing is sent', async () => {
    fakeServer(EMPTY_CONTRACT)
    wrap(<HrContractTab cardId="card-1" />)
    await screen.findByTestId('hr-contract-form')

    // A fixed-term contract needs an end date.
    await fillGoodForm('fixed_term', null)
    fireEvent.click(screen.getByTestId('hr-contract-save'))
    expect(await screen.findByText('A fixed-term contract needs an end date.')).toBeInTheDocument()
    expect(clientMock.post).not.toHaveBeenCalledWith(CONTRACTS, expect.anything())

    // The end date is not before the start date.
    fireEvent.change(screen.getByLabelText(labelled('End date')), { target: { value: '2026-01-01' } })
    fireEvent.click(screen.getByTestId('hr-contract-save'))
    expect(await screen.findByText('The contract ends before it starts.')).toBeInTheDocument()
    expect(clientMock.post).not.toHaveBeenCalledWith(CONTRACTS, expect.anything())

    // The salary is an amount above zero.
    fireEvent.change(input('hr-contract-salary'), { target: { value: '0' } })
    fireEvent.click(screen.getByTestId('hr-contract-save'))
    expect(await screen.findByText('The salary is written with digits only.')).toBeInTheDocument()
    expect(clientMock.post).not.toHaveBeenCalledWith(CONTRACTS, expect.anything())

    // The salary carries at most two decimals.
    fireEvent.change(input('hr-contract-salary'), { target: { value: '1.234' } })
    fireEvent.click(screen.getByTestId('hr-contract-save'))
    expect(await screen.findByText('The salary is written with digits only.')).toBeInTheDocument()
    expect(clientMock.post).not.toHaveBeenCalledWith(CONTRACTS, expect.anything())

    // A probation of 'none' needs a typed reason.
    fireEvent.change(input('hr-contract-salary'), { target: { value: '150000' } })
    fireEvent.change(input('hr-contract-probation-reason'), { target: { value: '' } })
    fireEvent.click(screen.getByTestId('hr-contract-save'))
    expect(await screen.findByText('Write why there is no probation.')).toBeInTheDocument()
    expect(clientMock.post).not.toHaveBeenCalledWith(CONTRACTS, expect.anything())

    // The dates of the probation are in order.
    fireEvent.change(input('hr-contract-probation-months'), { target: { value: '3' } })
    fireEvent.change(screen.getByLabelText(labelled('Probation from')), { target: { value: '2026-04-15' } })
    fireEvent.change(screen.getByLabelText(labelled('Probation to')), { target: { value: '2026-01-15' } })
    fireEvent.click(screen.getByTestId('hr-contract-save'))
    expect(await screen.findByText('The probation starts after it ends.')).toBeInTheDocument()
    expect(clientMock.post).not.toHaveBeenCalledWith(CONTRACTS, expect.anything())
  })

  it('C3 an open-ended contract carries no end date', async () => {
    // A contract of the server that carries one anyway: the form refuses it before the server is asked.
    fakeServer({
      ...EMPTY_CONTRACT,
      contract: { kind: 'open_ended', contract_date: '2026-01-10', start_date: '2026-01-15', end_date: '2027-01-15' },
    })
    wrap(<HrContractTab cardId="card-1" />)
    await waitFor(() => expect(select('Kind of the contract').value).toBe('open_ended'))

    fireEvent.change(input('hr-contract-salary'), { target: { value: '150000' } })
    fireEvent.change(input('hr-contract-probation-reason'), { target: { value: 'No probation for the new hire' } })
    fireEvent.click(screen.getByTestId('hr-contract-save'))
    expect(await screen.findByText('An open-ended contract carries no end date.')).toBeInTheDocument()
    expect(clientMock.post).not.toHaveBeenCalledWith(CONTRACTS, expect.anything())
  })

  it('C3 a probation of four months is a warning, never a refusal: the contract is saved', async () => {
    fakeServer(EMPTY_CONTRACT)
    wrap(<HrContractTab cardId="card-1" />)
    await screen.findByTestId('hr-contract-form')

    await fillGoodForm()
    fireEvent.change(input('hr-contract-probation-months'), { target: { value: '4' } })
    fireEvent.change(screen.getByLabelText(labelled('Probation from')), { target: { value: '2026-01-15' } })
    expect(await screen.findByTestId('hr-contract-probation-warning')).toHaveTextContent(
      'The probation is longer than three months.',
    )
    fireEvent.click(screen.getByTestId('hr-contract-save'))
    await waitFor(() => expect(clientMock.post).toHaveBeenCalledWith(CONTRACTS, expect.anything()))
  })

  it('C4 the save sends the twelve fields of the form and nothing else, and the number is shown', async () => {
    fakeServer(EMPTY_CONTRACT)
    wrap(<HrContractTab cardId="card-1" />)
    await screen.findByTestId('hr-contract-form')

    await fillGoodForm()
    fireEvent.change(input('hr-contract-probation-months'), { target: { value: '3' } })
    fireEvent.change(screen.getByLabelText(labelled('Probation from')), { target: { value: '2026-01-15' } })
    fireEvent.click(screen.getByTestId('hr-contract-save'))
    await waitFor(() => expect(clientMock.post).toHaveBeenCalledWith(CONTRACTS, expect.anything()))

    const body = lastBody()
    expect(Object.keys(body).sort()).toEqual(
      [
        'contract_date',
        'end_date',
        'kind',
        'probation_from',
        'probation_months',
        'probation_reason',
        'probation_to',
        'salary',
        'start_date',
        'unit_id',
        'work_place',
        'conclusion_place',
        'position_id',
      ].sort(),
    )
    expect(body).toEqual({
      kind: 'fixed_term',
      contract_date: '2026-01-10',
      start_date: '2026-01-15',
      end_date: '2027-01-15',
      unit_id: 'u-1',
      position_id: 'p-1',
      work_place: '',
      conclusion_place: '',
      salary: '150000',
      probation_months: 3,
      probation_from: '2026-01-15',
      probation_to: '2026-04-15',
      probation_reason: '',
    })
    // The employee, the number, the state and the source belong to the server.
    expect(body).not.toHaveProperty('employee_id')
    expect(body).not.toHaveProperty('number')
    expect(body).not.toHaveProperty('state')
    expect(body).not.toHaveProperty('source')

    // The number of the saved contract is shown, and the toast names it.
    expect(await screen.findByTestId('hr-contract-number')).toHaveTextContent('Д-000012')
    expect(await screen.findByText('The contract is saved. Its number is Д-000012.')).toBeInTheDocument()

    // The second save rewrites the row: the same number, no second row.
    fireEvent.click(screen.getByTestId('hr-contract-save'))
    await waitFor(() => expect(clientMock.post.mock.calls.filter(c => c[0] === CONTRACTS).length).toBe(2))
    expect(lastBody()).toEqual(body)
    expect(screen.getByTestId('hr-contract-number')).toHaveTextContent('Д-000012')
  })

  it('C5 the refusal of the server that names a field stands under that field', async () => {
    fakeServer(EMPTY_CONTRACT)
    clientMock.post.mockImplementation(async (path: string, body?: unknown) => {
      if (path === ENTITIES) {
        const type = (body as { entity_type?: string } | undefined)?.entity_type
        return { items: type === 'org_unit' ? [UNIT] : [POSITION], next_cursor: null }
      }
      throw { status: 422, details: { reason: 'field_invalid', field: 'salary' } }
    })
    wrap(<HrContractTab cardId="card-1" />)
    await screen.findByTestId('hr-contract-form')

    await fillGoodForm()
    fireEvent.change(input('hr-contract-probation-months'), { target: { value: '3' } })
    fireEvent.change(screen.getByLabelText(labelled('Probation from')), { target: { value: '2026-01-15' } })
    fireEvent.click(screen.getByTestId('hr-contract-save'))

    const message = 'The server refused the value of Salary (tenge).'
    expect(await screen.findByText(message)).toBeInTheDocument()
    const salary = input('hr-contract-salary')
    const errorId = salary.getAttribute('aria-describedby')
    expect(errorId).toBeTruthy()
    expect(document.getElementById(errorId!)).toHaveTextContent(message)
  })

  it('C5 every refusal of the server has its own line', async () => {
    const refusals: Array<[unknown, string]> = [
      [
        { status: 422, details: { detail: 'contract_already_posted' } },
        'The contract of this employee came through the hiring and is not rewritten here; go through the hiring.',
      ],
      [
        { status: 422, details: { detail: 'card_read_only' } },
        'The card of this employee is closed: the contract is not written here.',
      ],
      [{ status: 404, details: { detail: 'not found' } }, 'The card of this employee is not found in this company.'],
      [{ status: 403, details: { detail: 'forbidden' } }, 'You have no access to the HR module.'],
    ]

    for (const [refusal, line] of refusals) {
      fakeServer(EMPTY_CONTRACT)
      clientMock.post.mockImplementation(async (path: string, body?: unknown) => {
        if (path === ENTITIES) {
          const type = (body as { entity_type?: string } | undefined)?.entity_type
          return { items: type === 'org_unit' ? [UNIT] : [POSITION], next_cursor: null }
        }
        throw refusal
      })
      wrap(<HrContractTab cardId="card-1" />)
      await screen.findByTestId('hr-contract-form')
      await fillGoodForm()
      fireEvent.change(input('hr-contract-probation-months'), { target: { value: '3' } })
      fireEvent.change(screen.getByLabelText(labelled('Probation from')), { target: { value: '2026-01-15' } })
      fireEvent.click(screen.getByTestId('hr-contract-save'))

      expect(await screen.findByTestId('hr-contract-error')).toHaveTextContent(line)
      cleanup()
    }
  })

  it('C6 a read-only card shows the values, with no save button and no enabled input', async () => {
    fakeServer(SAVED_CONTRACT)
    wrap(<HrContractTab cardId="card-1" readOnly />)

    await waitFor(() => expect(input('hr-contract-salary').value).toBe('150000'))
    expect(screen.queryByTestId('hr-contract-save')).not.toBeInTheDocument()
    const controls = document.querySelectorAll('input, select, textarea')
    expect(controls.length).toBeGreaterThan(0)
    controls.forEach(control => expect(control).toBeDisabled())
  })

  it('C5b a read that fails shows the load error with a retry, and every refusal of the read its own line', async () => {
    const reads: Array<[unknown, string, boolean]> = [
      [{ status: 500, details: {} }, 'The contract of this employee cannot be read.', true],
      [{ status: 403, details: { detail: 'forbidden' } }, 'You have no access to the HR module.', false],
      [
        { status: 404, details: { detail: 'not found' } },
        'The card of this employee is not found in this company.',
        false,
      ],
    ]

    for (const [refusal, line, retryable] of reads) {
      clientMock.get.mockImplementation(async (path: string) => {
        if (path === CONTRACTS) throw refusal
        if (path === CALENDAR) {
          return { items: [], year: 2026, source: 'company', schedule: { hours_per_day: 8 }, today: '2026-12-24' }
        }
        return {}
      })
      clientMock.post.mockImplementation(async () => ({ items: [], next_cursor: null }))
      wrap(<HrContractTab cardId="card-1" />)

      // The load error names the read that failed and offers the read again; a refused read is not
      // read again (a retry of a refusal of the permission cannot succeed).
      expect(await screen.findByText(line)).toBeInTheDocument()
      if (retryable) {
        expect(screen.getByTestId('hr-contract-retry')).toBeInTheDocument()
      } else {
        expect(screen.queryByTestId('hr-contract-retry')).not.toBeInTheDocument()
      }
      cleanup()
    }
  })

  it('C5c a calendar that cannot be read says so on its own line and offers the read again', async () => {
    clientMock.get.mockImplementation(async (path: string) => {
      if (path === CONTRACTS) return SAVED_CONTRACT
      if (path === CALENDAR) throw { status: 500, details: {} }
      return {}
    })
    clientMock.post.mockImplementation(async () => ({ items: [], next_cursor: null }))
    wrap(<HrContractTab cardId="card-1" />)

    const line = await screen.findByTestId('hr-contract-working-time')
    // The line waits for the read that failed to settle: the calendar of the year of today and the
    // calendar of the year of the start date are two reads, and the line is empty between them.
    await waitFor(() =>
      expect(screen.getByTestId('hr-contract-working-time')).toHaveTextContent(
        'The working time of the company cannot be read.',
      ),
    )
    expect(screen.getByTestId('hr-contract-calendar-retry')).toBeInTheDocument()
    // The line never shows the hours of a calendar that did not answer.
    expect(line).not.toHaveTextContent('hours a day')
  })

  it('C6 a read-only card says why it is read-only', async () => {
    fakeServer(SAVED_CONTRACT)
    wrap(<HrContractTab cardId="card-1" readOnly />)

    await waitFor(() => expect(input('hr-contract-salary').value).toBe('150000'))
    expect(screen.getByTestId('hr-contract-readonly')).toHaveTextContent(
      'This card is read-only: the contract is shown here, it is not written here.',
    )
    cleanup()

    // The part that mounts the tab passes the reason it knows.
    fakeServer(SAVED_CONTRACT)
    wrap(<HrContractTab cardId="card-1" readOnly readOnlyReason="The card is archived." />)
    await waitFor(() => expect(input('hr-contract-salary').value).toBe('150000'))
    expect(screen.getByTestId('hr-contract-readonly')).toHaveTextContent('The card is archived.')
  })

  it('C7 the texts of the form are in English, Russian and Kazakh', async () => {
    const keys = [
      'hr.contract.card.title',
      'hr.contract.card.save',
      'hr.contract.card.retry',
      'hr.contract.card.workingTime',
      'hr.contract.card.workingTimeUnavailable',
      'hr.contract.card.term',
      'hr.contract.card.term.openEnded',
      'hr.contract.card.term.years',
      'hr.contract.card.term.months',
      'hr.contract.card.term.days',
      'hr.contract.card.number',
      'hr.contract.card.number.empty',
      'hr.contract.card.state',
      'hr.contract.card.state.empty',
      'hr.contract.card.state.other',
      'hr.contract.card.readOnly',
      'hr.contract.card.saved',
      'hr.contract.card.loadError',
      'hr.contract.card.refusal.field',
      'hr.contract.card.refusal.cardReadOnly',
      'hr.contract.card.refusal.alreadyPosted',
      'hr.contract.card.refusal.notFound',
      'hr.contract.card.refusal.forbidden',
      'hr.contract.card.refusal.failed',
    ]
    for (const key of keys) {
      expect(hrMessages.en[key], key).toBeTruthy()
      expect(hrMessages.ru[key], key).toBeTruthy()
      expect(hrMessages.kk[key], key).toBeTruthy()
      // A Kazakh text that is a copy of the Russian one needs an allowlist entry; this slice has none.
      expect(hrMessages.kk[key], key).not.toBe(hrMessages.ru[key])
    }

    fakeServer(SAVED_CONTRACT)
    wrap(<HrContractTab cardId="card-1" />, 'ru')
    await waitFor(() => expect(picker('hr-contract-kind').value).toBe('fixed_term'))
    expect(screen.getByText('Трудовой договор')).toBeInTheDocument()
    expect(screen.getByTestId('hr-contract-state')).toHaveTextContent('Действует')
    expect(screen.getByTestId('hr-contract-save')).toHaveTextContent('Сохранить договор')
    cleanup()

    fakeServer(SAVED_CONTRACT)
    wrap(<HrContractTab cardId="card-1" />, 'kk')
    await waitFor(() => expect(picker('hr-contract-kind').value).toBe('fixed_term'))
    expect(screen.getByText('Еңбек шарты')).toBeInTheDocument()
    expect(screen.getByTestId('hr-contract-state')).toHaveTextContent('Күші бар')
    expect(screen.getByTestId('hr-contract-save')).toHaveTextContent('Шартты сақтау')
  })
})

describe('T-5366 the signer of the contract form', () => {
  const posted = () => clientMock.post.mock.calls.filter((call) => call[0] === CONTRACTS)
  const STORED = { signer_id: 's-9', name: 'Invented Former', title: 'Director', basis: 'charter' }
  const signer = () => document.querySelector('select[name="hr-signer"]') as HTMLSelectElement

  it('sends the chosen signer with the terms', async () => {
    fakeServerWithSigners()
    wrap(<HrContractTab cardId="card-1" />)
    await screen.findByTestId('hr-contract-form')
    await fillGoodForm()
    await chooseDeputy()
    fireEvent.click(screen.getByTestId('hr-contract-save'))
    await waitFor(() => expect(posted()).toHaveLength(1))
    expect(posted()[0][1]).toMatchObject({ signer_id: 's-2' })
  })

  it('shows the stored signer only while the date it was stored for stands', async () => {
    fakeServerWithSigners({ ...SAVED_CONTRACT, signer_snapshot: STORED })
    wrap(<HrContractTab cardId="card-1" />)
    await waitFor(() => expect(signer()?.value).toBe('s-9'))
    fireEvent.change(screen.getByLabelText(labelled('Date of the contract')), { target: { value: '2026-02-01' } })
    await waitFor(() => expect(signer()?.value).toBe('s-1'))
  })

  it('says for a posted row without a stored signer that the main signer of the date signs', async () => {
    fakeServerWithSigners(SAVED_CONTRACT)
    wrap(<HrContractTab cardId="card-1" />)
    expect(await screen.findByTestId('hr-signer-by-date')).toHaveTextContent('Prints: Invented Director, main signer')
    await screen.findByRole('option', { name: /Invented Deputy/ })
    expect(signer().value).toBe('')
  })
})

