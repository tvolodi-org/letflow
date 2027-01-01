// @vitest-environment jsdom
/** HR slice H9, build row H9-3 (BP-HR-91): the working calendar of a year.
 *
 *  Every test drives the screen the way the officer does (read the days of the year, take the country
 *  default over, open a day in the panel) and reads what the server was asked for. The dates are
 *  clock-relative and the names invented (D-261). */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { MemoryRouter, useRoutes } from 'react-router-dom'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import { ToastContainer } from '@/components/ui/Toast'
import { hrRouteObjects } from '../hrRoutes'
import { MONTH_NAMES } from '../hrMessages'
import { useUiLocaleStore } from '@/i18n/uiLocaleStore'

expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid-hr' }, isAuthenticated: true }),
}))
const clientMock = vi.hoisted(() => ({ get: vi.fn(), post: vi.fn(), patch: vi.fn(), put: vi.fn(), delete: vi.fn() }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))

const BASE = '/api/v1/modules/hr/working-calendar'

const pad = (n: number) => String(n).padStart(2, '0')
/** The year and the month the screen opens on: the year and the month of the day (no literal calendar date). */
const YEAR = new Date().getUTCFullYear()
const iso = (n: number) => `${YEAR}-${pad(new Date().getUTCMonth() + 1)}-${pad(n)}`
/** The day of the "server" of the fake: the payload carries it (the grid marks it as "today"). */
const TODAY = `${YEAR}-${pad(new Date().getUTCMonth() + 1)}-${pad(new Date().getUTCDate())}`

/** An invented day of the company's own calendar. */
const DAY = {
  id: 'd-1',
  date: iso(1),
  kind: 'public_holiday',
  name: 'The first day of the month',
  state: 'active',
  source: 'company',
  pair_id: null,
  changed_by: 'u-1',
  changed_by_name: 'Aigerim Sadykova',
  updated_at: `${TODAY}T09:00:00Z`,
}
/** The second day of a swap: the day off that is moved and the Saturday that is worked instead. */
const DAY2 = { ...DAY, id: 'd-2', date: iso(8), kind: 'day_off_moved', name: 'The day off of the 8th', pair_id: 'd-3' }
const DAY3 = { ...DAY, id: 'd-3', date: iso(15), kind: 'worked_instead', name: 'Worked instead of the day off', pair_id: 'd-2' }

const OWN_YEAR = {
  items: [DAY, DAY2, DAY3],
  year: YEAR,
  source: 'company',
  schedule: { hours_per_day: 8 },
  today: TODAY,
}
/** The rows of the country default: they carry no id, so there is no day of them to open. */
const COUNTRY_YEAR = {
  items: [DAY, DAY2, DAY3].map((row) => ({
    ...row,
    id: null,
    source: 'country',
    pair_id: null,
    changed_by: null,
    changed_by_name: null,
    updated_at: null,
  })),
  year: YEAR,
  source: 'country',
  schedule: { hours_per_day: 8 },
  today: TODAY,
}

/** A year the country has no default for (the pack holds no file for it): the list carries no row. */
const NO_DEFAULT_YEAR = {
  ...OWN_YEAR,
  items: [],
  source: 'country',
}

/** The change log of the open day (REQ-956): the lines of the tenant's own audit chain, newest first.
 *  The correction of the NAME alone writes a line whose old and new values are the same (the chain
 *  carries no name), so the line shows the actor, the moment and the action and no difference. */
const HISTORY = {
  items: [
    {
      action: 'hr_calendar_day.changed',
      timestamp: `${TODAY}T09:30:00.000000Z`,
      actor_name: 'Aigerim Sadykova',
      before_state: { date: iso(1), kind: 'public_holiday', state: 'active' },
      after_state: { date: iso(1), kind: 'public_holiday', state: 'active' },
    },
    {
      action: 'hr_calendar_day.created',
      timestamp: `${TODAY}T09:00:00.000000Z`,
      actor_name: 'Aigerim Sadykova',
      before_state: null,
      after_state: { date: iso(1), kind: 'public_holiday', state: 'active' },
    },
  ],
  truncated: false,
}

/** The problem of the server: the CODE is in the extension `reason` and `detail` is the constant
 *  "request refused" (`RouterKit.unprocessable/3` and `Error.serialise/1`); the client keeps the whole
 *  problem body in `details` (`web/src/api/client.ts`), so the code is `details.reason`. */
function problem(status: number, reason?: string) {
  return {
    status,
    message: 'x',
    code: String(status),
    details: { type: 'about:blank', title: 'x', status, detail: 'request refused', reason },
  }
}

/** The fake server of the screen: the days of the year, the day that is open, the change log of the
 *  open day and the take-over. */
function fakeServer(year: unknown = OWN_YEAR, takeOverRefusal: unknown = null, history: unknown = HISTORY) {
  clientMock.get.mockImplementation(async (path: string) => {
    if (path === BASE) return year
    if (path.endsWith('/history')) return history
    if (path.startsWith(`${BASE}/`)) return DAY
    return {}
  })
  if (takeOverRefusal) clientMock.post.mockRejectedValue(takeOverRefusal)
  else clientMock.post.mockResolvedValue({ id: 'y-1', year: YEAR, source: 'company' })
}

function renderPage(at = '/admin/hr/calendar') {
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

function Routes() {
  return useRoutes(hrRouteObjects)
}

beforeEach(() => {
  clientMock.get.mockReset()
  clientMock.post.mockReset()
  clientMock.patch.mockReset()
  clientMock.put.mockReset()
  clientMock.delete.mockReset()
})
afterEach(() => cleanup())

describe('H9-3 the working calendar of a year', () => {
  it('shows the days of the year, the state of the year and the schedule', async () => {
    fakeServer()
    renderPage()
    expect(await screen.findByText('Working calendar')).toBeInTheDocument()
    const row = await screen.findByTestId(`hr-calendar-row-${iso(1)}`)
    expect(within(row).getByText('The first day of the month')).toBeInTheDocument()
    expect(within(row).getByText('Public holiday')).toBeInTheDocument()
    expect(screen.getByText("This year is the calendar of this company.")).toBeInTheDocument()
    expect(screen.getByText('Schedule: 5 days a week, 8 hours a day')).toBeInTheDocument()
    expect(clientMock.get).toHaveBeenCalledWith(BASE, { year: String(YEAR) })
  })

  it('names the month of the grid in the language of the screen', async () => {
    fakeServer()
    renderPage()
    const heading = await screen.findByTestId('hr-calendar-month')
    expect(heading).toHaveTextContent(`${MONTH_NAMES.en[new Date().getUTCMonth()]} ${YEAR}`)
    // The code of the month is not what the heading shows.
    expect(heading.textContent).not.toContain(`${YEAR}-${pad(new Date().getUTCMonth() + 1)}`)
  })

  it('shows the country default and takes it over with one button', async () => {
    fakeServer(COUNTRY_YEAR)
    renderPage()
    expect(
      await screen.findByText('This year is still the country default. Take it over to make it the calendar of this company.'),
    ).toBeInTheDocument()

    fireEvent.click(screen.getByTestId('hr-calendar-take-over'))
    fireEvent.click(await screen.findByText('Take it over'))

    await waitFor(() => expect(clientMock.post).toHaveBeenCalledWith(`${BASE}/${YEAR}/take-over`, {}))
    expect(await screen.findByText('The year is the calendar of this company now.')).toBeInTheDocument()
  })

  it('says that the country has no default for the year and opens the company calendar for it', async () => {
    fakeServer(NO_DEFAULT_YEAR)
    renderPage()

    // the country default is NOT in force for this year: the screen says so
    expect(
      await screen.findByText(
        `The country has no default for ${YEAR}. Open the calendar of this company for that year.`,
      ),
    ).toBeInTheDocument()
    expect(
      screen.queryByText(
        'This year is still the country default. Take it over to make it the calendar of this company.',
      ),
    ).toBeNull()
    expect(
      await screen.findByText(
        `The country has no default for ${YEAR}. Open the calendar of this company and enter the days of the year.`,
      ),
    ).toBeInTheDocument()

    // the button opens the company's own calendar for that year, not the country default
    const button = screen.getByTestId('hr-calendar-take-over')
    expect(button).toHaveTextContent(`Open the company's calendar for ${YEAR}`)

    fireEvent.click(button)
    expect(await screen.findByText(`Open the calendar of this company for ${YEAR}?`)).toBeInTheDocument()
    fireEvent.click(screen.getByText('Open it'))

    await waitFor(() => expect(clientMock.post).toHaveBeenCalledWith(`${BASE}/${YEAR}/take-over`, {}))
  })

  it('refuses the second take-over of the same year with a readable sentence', async () => {
    fakeServer(COUNTRY_YEAR, problem(422, 'calendar_year_taken'))
    renderPage()
    fireEvent.click(await screen.findByTestId('hr-calendar-take-over'))
    fireEvent.click(await screen.findByText('Take it over'))

    expect(await screen.findByText('This year is already the calendar of this company.')).toBeInTheDocument()
  })

  it('names the refusal of the take-over when the officer may not keep the calendar', async () => {
    fakeServer(COUNTRY_YEAR, problem(403))
    renderPage()
    fireEvent.click(await screen.findByTestId('hr-calendar-take-over'))
    fireEvent.click(await screen.findByText('Take it over'))

    expect(await screen.findByText('You may not keep the working calendar of this company.')).toBeInTheDocument()
  })

  it('opens a day of the list in the panel', async () => {
    fakeServer()
    renderPage()
    fireEvent.click(await screen.findByTestId(`hr-calendar-row-${iso(1)}`))

    const facts = await screen.findByTestId('hr-calendar-day-facts')
    expect(within(facts).getByText('Public holiday')).toBeInTheDocument()
    expect(within(facts).getByText("The company's own")).toBeInTheDocument()
  })

  it('reads the year the officer asks for', async () => {
    fakeServer()
    renderPage()
    const field = await screen.findByTestId('hr-calendar-year')
    fireEvent.change(field, { target: { value: String(YEAR - 1) } })
    fireEvent.click(screen.getByTestId('hr-calendar-year-show'))

    await waitFor(() => expect(clientMock.get).toHaveBeenCalledWith(BASE, { year: String(YEAR - 1) }))
  })

  it('says that a year without a day of its own is empty', async () => {
    fakeServer({ ...OWN_YEAR, items: [] })
    renderPage()
    expect(await screen.findByText('No special day in this year')).toBeInTheDocument()
  })

  it('says why the calendar could not be loaded and offers the retry', async () => {
    clientMock.get.mockRejectedValue(problem(500))
    renderPage()
    expect(await screen.findByText('Something went wrong loading this content.')).toBeInTheDocument()
    expect(screen.getByText('Retry')).toBeInTheDocument()
  })

  it('says that the HR module is not installed in this company', async () => {
    clientMock.get.mockRejectedValue(problem(404))
    renderPage()
    expect(await screen.findByText('The HR module is not installed in this company.')).toBeInTheDocument()
  })

  it('names who changed the day and when, in the card and in the list', async () => {
    fakeServer()
    renderPage()
    fireEvent.click(await screen.findByTestId(`hr-calendar-row-${iso(1)}`))

    const facts = await screen.findByTestId('hr-calendar-day-facts')
    expect(within(facts).getByText('Aigerim Sadykova')).toBeInTheDocument()

    const row = await screen.findByTestId(`hr-calendar-row-${iso(1)}`)
    expect(within(row).getByTestId('datatable-cell-changed')).toHaveTextContent('Aigerim Sadykova')
  })

  it('marks the day of the server as today in the month grid', async () => {
    fakeServer()
    renderPage()
    await screen.findByTestId('hr-calendar-month')
    const cell = document.querySelector(`[data-date="${TODAY}"]`)
    expect(cell?.className).toContain('lf-calendar__day--today')
  })

  // The change log of the open day (REQ-956, build row H9-5): the officer who keeps the calendar
  // answers "who moved this holiday, and when" on the card of the day.
  it('asks for the change log of the open day and shows its lines', async () => {
    fakeServer()
    renderPage()
    fireEvent.click(await screen.findByTestId(`hr-calendar-row-${iso(1)}`))

    const section = await screen.findByTestId('hr-calendar-history')
    expect(clientMock.get).toHaveBeenCalledWith(`${BASE}/d-1/history`)

    // the lines, newest first: the correction and then the create
    const actions = within(section).getAllByTestId('datatable-cell-action')
    expect(actions).toHaveLength(2)
    expect(actions[0]).toHaveTextContent('Corrected')
    expect(actions[1]).toHaveTextContent('Created')

    // who wrote the line and when
    const actors = within(section).getAllByTestId('datatable-cell-actor')
    expect(actors[0]).toHaveTextContent('Aigerim Sadykova')
    expect(actors[1]).toHaveTextContent('Aigerim Sadykova')
    const moments = within(section).getAllByTestId('datatable-cell-when')
    expect(moments[0].textContent).not.toBe('')

    // the head of the first column names the COLUMN, not the card: the card is the "Change log" and the
    // column holds what was done (the gui_review finding of 28 Dec 2026)
    expect(within(section).getByTestId('datatable-header-action')).toHaveTextContent('Action')
    expect(within(section).getByTestId('datatable-header-action')).not.toHaveTextContent('Change log')
  })

  it('says that a day with no line of its own has an empty change log', async () => {
    fakeServer(OWN_YEAR, null, { items: [], truncated: false })
    renderPage()
    fireEvent.click(await screen.findByTestId(`hr-calendar-row-${iso(1)}`))

    expect(await screen.findByTestId('hr-calendar-history-empty')).toHaveTextContent(
      'This day has no change yet.',
    )
  })

  // The first open: the owner checklist 4 ("on first open the first item is selected"). The selection of the
  // first item belongs to the wide host (a narrow one keeps the list first), so the width of the host is
  // faked here — the same way the test of the shell does it (`useListSelection.test.tsx`).
  describe('on a wide host', () => {
    const original = Object.getOwnPropertyDescriptor(HTMLElement.prototype, 'clientWidth')
    beforeEach(() => {
      Object.defineProperty(HTMLElement.prototype, 'clientWidth', { configurable: true, get: () => 1200 })
    })
    afterEach(() => {
      if (original) Object.defineProperty(HTMLElement.prototype, 'clientWidth', original)
    })

    it('opens the first day of the year in the panel', async () => {
      fakeServer()
      renderPage()
      const facts = await screen.findByTestId('hr-calendar-day-facts')
      expect(within(facts).getByText('The first day of the month')).toBeInTheDocument()
      expect(within(facts).getByText('Public holiday')).toBeInTheDocument()
    })

    it('opens no day of the country default: its rows carry no id', async () => {
      fakeServer(COUNTRY_YEAR)
      renderPage()
      expect(
        await screen.findByText('This year is still the country default. Take it over to make it the calendar of this company.'),
      ).toBeInTheDocument()
      expect(screen.queryByTestId('hr-calendar-day-facts')).toBeNull()
    })
  })
})

// T-5634: before the server has named the day of the tenant, the screen takes the browser's own day,
// never the UTC one.
describe('the year the screen opens on (T-5634)', () => {
  afterEach(() => {
    vi.useRealTimers()
    vi.unstubAllEnvs()
  })

  it('asks for the year of the local day at a year change, not the UTC year', async () => {
    vi.stubEnv('TZ', 'Pacific/Kiritimati')
    vi.useFakeTimers({ toFake: ['Date'] })
    vi.setSystemTime(new Date('2026-12-31T20:00:00Z'))
    clientMock.get.mockImplementation(() => new Promise(() => {}))
    renderPage()
    await waitFor(() => expect(clientMock.get).toHaveBeenCalledWith(BASE, { year: '2027' }))
    expect(clientMock.get).not.toHaveBeenCalledWith(BASE, { year: '2026' })
  })
})

// T-5634: the line above the name of the open day is the shared date text of the language.
describe('the date above the name of the open day (T-5634)', () => {
  afterEach(() => useUiLocaleStore.getState().setLocaleTransient(null))

  const dmy = iso(1).split('-').reverse().join('-')

  it.each([
    ['en', iso(1)],
    ['ru', dmy],
    ['kk', dmy],
  ])('writes it in the date form of %s', async (locale, text) => {
    useUiLocaleStore.getState().setLocaleTransient(locale as 'en' | 'ru' | 'kk')
    fakeServer()
    renderPage('/admin/hr/calendar/day/d-1')
    const header = await screen.findByTestId('detail-header')
    expect(header.querySelector('.lf-detail-head__path')?.textContent).toBe(text)
  })
})
