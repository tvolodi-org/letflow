// @vitest-environment jsdom
/** HR slice H9, build row H9-4 (BP-HR-92, -93, -94): the writes of the working calendar.
 *
 *  Every test drives the screen the way the officer does (enter a day, swap, correct, cancel, delete, print)
 *  and reads what the server was asked for. The dates are clock-relative and the names invented (D-261). */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { MemoryRouter, useRoutes } from 'react-router-dom'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import { ToastContainer } from '@/components/ui/Toast'
import { hrRouteObjects } from '../hrRoutes'

expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid-hr' }, isAuthenticated: true }),
}))
const clientMock = vi.hoisted(() => ({ get: vi.fn(), post: vi.fn(), patch: vi.fn(), put: vi.fn(), delete: vi.fn(), getBlob: vi.fn() }))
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

/** The fake server of the screen: the days of the year, the day that is open and the take-over. */
function fakeServer(year: unknown = OWN_YEAR, takeOverRefusal: unknown = null) {
  clientMock.get.mockImplementation(async (path: string) => {
    if (path === BASE) return year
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
  clientMock.getBlob.mockReset()
})
afterEach(() => cleanup())


const DAYPATH = `/admin/hr/calendar/day/${DAY.id}`
const typeDate = (testId: string, value: string) =>
  fireEvent.change(screen.getByTestId(testId).querySelector('input') as HTMLInputElement, { target: { value } })

describe('H9-4 the writes of the working calendar', () => {
  it('enters a day: the date, the kind and the name go to the server as one row', async () => {
    fakeServer()
    clientMock.post.mockResolvedValue({ ...DAY, id: 'd-9', date: iso(20), name: 'Invented holiday' })
    renderPage()
    fireEvent.click(await screen.findByTestId('hr-calendar-new'))
    typeDate('hr-calendar-form-date', iso(20))
    fireEvent.change(screen.getByTestId('hr-calendar-form-name'), { target: { value: 'Invented holiday' } })
    fireEvent.click(screen.getByTestId('hr-calendar-form-save'))
    await waitFor(() =>
      expect(clientMock.post).toHaveBeenCalledWith(BASE, { date: iso(20), kind: 'public_holiday', name: 'Invented holiday' }),
    )
    expect(await screen.findByText('The day is saved.')).toBeInTheDocument()
  })

  it('writes a substitute day off alone: one row, no second date', async () => {
    fakeServer()
    clientMock.post.mockResolvedValue({ ...DAY, id: 'd-7', date: iso(21), kind: 'day_off_moved', name: 'Invented substitute' })
    renderPage()
    fireEvent.click(await screen.findByTestId('hr-calendar-new'))
    fireEvent.change(screen.getByLabelText('Kind'), { target: { value: 'day_off_moved' } })
    typeDate('hr-calendar-form-date', iso(21))
    fireEvent.change(screen.getByTestId('hr-calendar-form-name'), { target: { value: 'Invented substitute' } })
    fireEvent.click(screen.getByTestId('hr-calendar-form-save'))
    await waitFor(() =>
      expect(clientMock.post).toHaveBeenCalledWith(BASE, { date: iso(21), kind: 'day_off_moved', name: 'Invented substitute' }),
    )
  })

  it('does not send a form with no date or no name and says which field is empty', async () => {
    fakeServer()
    renderPage()
    fireEvent.click(await screen.findByTestId('hr-calendar-new'))
    fireEvent.click(screen.getByTestId('hr-calendar-form-save'))
    expect((await screen.findAllByText('Fill in this field.')).length).toBeGreaterThanOrEqual(2)
    expect(clientMock.post).not.toHaveBeenCalled()
  })

  it('writes a swap as ONE act with two dates', async () => {
    fakeServer()
    clientMock.post.mockResolvedValue({ ...DAY2, id: 'd-8' })
    renderPage()
    fireEvent.click(await screen.findByTestId('hr-calendar-new-swap'))
    expect(await screen.findByTestId('hr-calendar-kind-hint')).toHaveTextContent('In a swap the kind is set by the swap')
    typeDate('hr-calendar-form-date', iso(22))
    typeDate('hr-calendar-form-second-date', iso(27))
    fireEvent.change(screen.getByTestId('hr-calendar-form-name'), { target: { value: 'Invented transfer' } })
    fireEvent.click(screen.getByTestId('hr-calendar-form-save'))
    await waitFor(() =>
      expect(clientMock.post).toHaveBeenCalledWith(BASE, {
        date: iso(22),
        kind: 'day_off_moved',
        name: 'Invented transfer',
        second_date: iso(27),
        second_kind: 'worked_instead',
      }),
    )
  })

  it('shows the refusal of the server in the form and writes nothing more', async () => {
    fakeServer()
    clientMock.post.mockRejectedValue(problem(422, 'calendar_year_not_taken'))
    renderPage()
    fireEvent.click(await screen.findByTestId('hr-calendar-new'))
    typeDate('hr-calendar-form-date', iso(20))
    fireEvent.change(screen.getByTestId('hr-calendar-form-name'), { target: { value: 'Invented holiday' } })
    fireEvent.click(screen.getByTestId('hr-calendar-form-save'))
    expect(
      await screen.findByText('This year is not the calendar of this company yet. Take the country default over first.'),
    ).toBeInTheDocument()
  })

  it('corrects the open day with a PATCH and moves the other half of a swap', async () => {
    fakeServer()
    clientMock.get.mockImplementation(async (path: string) => {
      if (path === BASE) return OWN_YEAR
      return DAY2
    })
    clientMock.patch.mockResolvedValue({ ...DAY2, name: 'Invented new name' })
    renderPage(`/admin/hr/calendar/day/${DAY2.id}`)
    fireEvent.click(await screen.findByTestId('hr-calendar-edit'))
    fireEvent.change(screen.getByTestId('hr-calendar-form-name'), { target: { value: 'Invented new name' } })
    typeDate('hr-calendar-form-second-date', iso(16))
    fireEvent.click(screen.getByTestId('hr-calendar-form-save'))
    await waitFor(() =>
      expect(clientMock.patch).toHaveBeenCalledWith(`${BASE}/${DAY2.id}`, {
        date: DAY2.date,
        kind: 'day_off_moved',
        name: 'Invented new name',
        second_date: iso(16),
      }),
    )
  })

  it('renames a swap half without moving its partner: the PATCH carries no second_date and the kind is locked', async () => {
    fakeServer()
    clientMock.get.mockImplementation(async (path: string) => (path === BASE ? OWN_YEAR : DAY3))
    clientMock.patch.mockResolvedValue({ ...DAY3, name: 'Invented again' })
    renderPage(`/admin/hr/calendar/day/${DAY3.id}`)
    fireEvent.click(await screen.findByTestId('hr-calendar-edit'))
    expect(screen.getByRole('combobox', { name: /kind/i })).toBeDisabled()
    expect(screen.getByText('The weekend day that is worked instead')).toBeInTheDocument()
    fireEvent.change(screen.getByTestId('hr-calendar-form-name'), { target: { value: 'Invented again' } })
    fireEvent.click(screen.getByTestId('hr-calendar-form-save'))
    await waitFor(() => expect(clientMock.patch).toHaveBeenCalled())
    expect(clientMock.patch.mock.calls[0][1]).toEqual({ date: DAY3.date, kind: 'worked_instead', name: 'Invented again' })
  })

  it('asks before it drops a day that was typed', async () => {
    fakeServer()
    renderPage()
    fireEvent.click(await screen.findByTestId('hr-calendar-new'))
    fireEvent.change(screen.getByTestId('hr-calendar-form-name'), { target: { value: 'Typed' } })
    fireEvent.click(screen.getByTestId('hr-calendar-form-cancel'))
    expect(await screen.findByText('Discard the day?')).toBeInTheDocument()
    expect(screen.getByTestId('hr-calendar-day-form')).toBeInTheDocument()
  })

  it('cancels the open day after a confirm', async () => {
    fakeServer()
    clientMock.post.mockResolvedValue({ ...DAY, state: 'cancelled' })
    renderPage(DAYPATH)
    fireEvent.click(await screen.findByTestId('hr-calendar-cancel'))
    fireEvent.click(within(await screen.findByTestId('confirm-dialog')).getByText('Cancel the day'))
    await waitFor(() => expect(clientMock.post).toHaveBeenCalledWith(`${BASE}/${DAY.id}/cancel`, {}))
    expect(await screen.findByText('The day is cancelled.')).toBeInTheDocument()
  })

  it('deletes the open day after a confirm', async () => {
    fakeServer()
    clientMock.delete.mockResolvedValue(undefined)
    renderPage(DAYPATH)
    fireEvent.click(await screen.findByTestId('hr-calendar-delete'))
    fireEvent.click(within(await screen.findByTestId('confirm-dialog')).getByText('Delete'))
    await waitFor(() => expect(clientMock.delete).toHaveBeenCalledWith(`${BASE}/${DAY.id}`))
    expect(await screen.findByText('The day is deleted.')).toBeInTheDocument()
  })

  it('says in the dialog why a delete is refused for a closed timesheet month', async () => {
    fakeServer()
    clientMock.delete.mockRejectedValue(problem(422, 'calendar_day_in_use'))
    renderPage(DAYPATH)
    fireEvent.click(await screen.findByTestId('hr-calendar-delete'))
    fireEvent.click(within(await screen.findByTestId('confirm-dialog')).getByText('Delete'))
    expect(
      await screen.findByText('A timesheet month of this year is closed. Cancel the day instead of deleting it.'),
    ).toBeInTheDocument()
  })

  it('disables the correction of a cancelled day and says why', async () => {
    fakeServer()
    clientMock.get.mockImplementation(async (path: string) => (path === BASE ? OWN_YEAR : { ...DAY, state: 'cancelled' }))
    renderPage(DAYPATH)
    expect(await screen.findByTestId('hr-calendar-edit')).toBeDisabled()
    expect(screen.getByTestId('hr-calendar-cancelled-hint')).toBeInTheDocument()
  })

  it('offers no write for the rows of the country default and offers only the empty form to print', async () => {
    fakeServer(COUNTRY_YEAR)
    renderPage()
    await screen.findByTestId('hr-calendar-take-over')
    expect(screen.queryByTestId('hr-calendar-new')).toBeNull()
    expect(screen.queryByTestId('hr-calendar-new-swap')).toBeNull()
    fireEvent.click(screen.getByTestId('hr-calendar-print'))
    expect(await screen.findByTestId('hr-calendar-print-empty-pdf-ru')).toBeInTheDocument()
    expect(screen.queryByTestId('hr-calendar-print-filled-pdf-ru')).toBeNull()
  })

  it('prints the year: the filled form of an own year and the empty layout', async () => {
    fakeServer()
    clientMock.getBlob.mockResolvedValue({
      blob: new Blob(['x']),
      contentType: 'application/pdf',
      contentDisposition: null,
      headers: new Headers(),
    })
    URL.createObjectURL = vi.fn(() => 'blob:x')
    URL.revokeObjectURL = vi.fn()
    renderPage()
    const trigger = await screen.findByTestId('hr-calendar-print')
    await waitFor(() => expect(trigger).not.toBeDisabled())
    fireEvent.click(trigger)
    fireEvent.click(await screen.findByTestId('hr-calendar-print-filled-pdf-ru'))
    await waitFor(() =>
      expect(clientMock.getBlob).toHaveBeenCalledWith(`${BASE}/print`, { year: String(YEAR), format: 'pdf', lang: 'ru' }),
    )
    fireEvent.click(screen.getByTestId('hr-calendar-print'))
    fireEvent.click(await screen.findByTestId('hr-calendar-print-empty-docx-kk'))
    await waitFor(() =>
      expect(clientMock.getBlob).toHaveBeenCalledWith(`${BASE}/print-empty`, { year: String(YEAR), format: 'docx', lang: 'kk' }),
    )
  })
})
