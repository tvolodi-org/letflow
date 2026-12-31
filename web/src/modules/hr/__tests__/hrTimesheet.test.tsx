// @vitest-environment jsdom
/** HR slice H6, row H6-4 (BP-PLATFORM-60): the month timesheet of the Chief HR Officer.
 *
 *  The screen shows the grid of the month, corrects one cell with a reason, removes the correction
 *  ("back to computed"), closes the month and reopens it with a reason, and shows the history. Every
 *  test drives the screen the way the officer does and reads what the server was asked for.
 *
 *  Invented people only (D-261).
 */
import { formatDate, formatDateTime } from '@/i18n/format'
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { MemoryRouter, useRoutes } from 'react-router-dom'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import { ToastContainer } from '@/components/ui/Toast'
import { useUiLocaleStore } from '@/i18n/uiLocaleStore'
import { hrRouteObjects } from '../hrRoutes'

expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid-hr' }, isAuthenticated: true }),
}))
const clientMock = vi.hoisted(() => ({ get: vi.fn(), getBlob: vi.fn(), put: vi.fn(), post: vi.fn(), patch: vi.fn(), delete: vi.fn() }))
const saveBlobMock = vi.hoisted(() => vi.fn())
vi.mock('@/lib/saveBlob', () => ({ saveBlob: saveBlobMock }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))

const CARD = '11111111-1111-1111-1111-111111111111'
const CORRECTION = '22222222-2222-2222-2222-222222222222'
const SHEET_PATH = '/api/v1/modules/hr/timesheets'

/** The page opens the month before today (a month is closed after its last day); the paths and the
 *  dates of the test follow it. */
const NOW = new Date()
const YEAR = NOW.getMonth() === 0 ? NOW.getFullYear() - 1 : NOW.getFullYear()
const MONTH = NOW.getMonth() === 0 ? 12 : NOW.getMonth()
const PAD = (n: number) => String(n).padStart(2, '0')
const THIRD_DAY = `${YEAR}-${PAD(MONTH)}-03`
const MONTH_PATH = `${SHEET_PATH}/${YEAR}/${MONTH}`

/** The sheet of the month the page asks for: one invented employee, one cell per day. */
function sheetFor(year: number, month: number) {
  const days = new Date(year, month, 0).getDate()
  const pad = (n: number) => String(n).padStart(2, '0')
  const cells = Array.from({ length: days }, (_, i) => ({
    date: `${year}-${pad(month)}-${pad(i + 1)}`,
    kind: 'worked_day',
    kinds: ['worked_day'],
    hours: '8' as string | null,
    code: 'hours',
    source: 'calendar',
    conflict: false,
    extra: [],
    correction_id: null as string | null,
  }))
  return {
    year,
    month,
    state: 'open',
    country: 'KZ',
    norm: { working_days: 20, hours: '160' },
    rows: [
      {
        card_id: CARD,
        full_name: 'Invented Person One',
        personnel_number: null,
        position_id: null,
        cells,
        totals: { days: 20, hours: '160', counts: {} },
      },
    ],
    legend: [{ kind: 'worked_day', code: 'hours', legend: null }],
    hour_kinds: ['worked_day', 'shortened_day', 'overtime', 'holiday_work'],
    warnings: {
      conflicts: [] as { card_id: string; date: string }[],
      kinds_without_code: [] as string[],
      calendar_missing: false,
    },
    month_id: '33333333-3333-3333-3333-333333333333',
  }
}

/** The fake server of the screen: the sheet of the month the path names, and the writes. */
function fakeServer(options: { state?: 'open' | 'closed'; onPost?: (path: string, body: unknown) => unknown } = {}) {
  clientMock.get.mockImplementation(async (path: string) => {
    const m = path.match(/\/timesheets\/(\d{4})\/(\d{1,2})/)
    if (m) {
      if (path.endsWith('/history')) return { items: [] }
      const sheet = sheetFor(Number(m[1]), Number(m[2]))
      if (options.state === 'closed') return { ...sheet, state: 'closed' }
      return sheet
    }
    return {}
  })
  clientMock.post.mockImplementation(async (path: string, body: unknown) => {
    if (options.onPost) {
      const answer = options.onPost(path, body)
      if (answer !== undefined) return answer
    }
    return { id: CORRECTION }
  })
  clientMock.delete.mockResolvedValue(undefined)
}

function problem(status: number, detail: string) {
  return { status, message: 'x', code: String(status), details: { type: 'about:blank', title: 'x', status, detail } }
}

function Routes() {
  return useRoutes(hrRouteObjects)
}

function renderPage() {
  const qc = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  return render(
    <QueryClientProvider client={qc}>
      <AccessStateProvider
        state={{ status: 'ready', info: { roles: [], platform_tenant: false, permissions: ['HrAccess'] } }}
      >
        <MemoryRouter initialEntries={['/hr/timesheets']}>
          <Routes />
        </MemoryRouter>
        <ToastContainer />
      </AccessStateProvider>
    </QueryClientProvider>,
  )
}

/** The cell of the third day of the month: the button of the grid. */
async function openThirdCell(): Promise<void> {
  await screen.findByText('Invented Person One')
  fireEvent.click(screen.getByTestId('hr-timesheet-cell-0-3'))
  await screen.findByLabelText('Kind of time')
}

beforeEach(() => {
  clientMock.get.mockReset()
  clientMock.post.mockReset()
  clientMock.delete.mockReset()
  clientMock.getBlob.mockReset()
  saveBlobMock.mockReset()
})
afterEach(() => cleanup())

describe('H6-4 the month timesheet of the officer', () => {
  it('shows the rows of the month, the norm and the legend', async () => {
    fakeServer()
    renderPage()
    expect(await screen.findByText('Invented Person One')).toBeInTheDocument()
    expect(screen.getByTestId('hr-timesheet-norm')).toHaveTextContent('20 working days, 160 hours')
    // the cell of a working day shows the hours (the code of the kind is the word "hours")
    expect(screen.getByTestId('hr-timesheet-cell-0-3')).toHaveTextContent('8')
    // the legend names the kind in the language of the screen, never the raw key or the word of the server
    expect(screen.getByTestId('hr-timesheet-legend')).toHaveTextContent('hours — Worked day')
    expect(screen.getByTestId('hr-timesheet-legend').textContent).not.toContain('worked_day')
  })

  it('names the conflict of a cell with a word, never with the glyph alone', async () => {
    clientMock.get.mockImplementation(async (path: string) => {
      const m = path.match(/\/timesheets\/(\d{4})\/(\d{1,2})/)
      if (m) {
        if (path.endsWith('/history')) return { items: [] }
        const sheet = sheetFor(Number(m[1]), Number(m[2]))
        const cell = sheet.rows[0].cells[4]
        cell.conflict = true
        cell.kind = 'sick_leave'
        cell.kinds = ['sick_leave', 'overtime']
        cell.code = 'Б'
        cell.hours = null
        sheet.warnings.conflicts.push({ card_id: CARD, date: cell.date })
        return sheet
      }
      return {}
    })
    renderPage()
    await screen.findByText('Invented Person One')

    const button = screen.getByTestId('hr-timesheet-cell-0-5')
    // the word names the conflict: for a screen reader and for a person who cannot see the glyph
    expect(button.querySelector('.sr-only')?.textContent).toBe('Conflict')
    expect(button).toHaveTextContent('Conflict')
    // the glyph stays decorative
    expect(button.querySelector('svg')?.getAttribute('aria-hidden')).toBe('true')
    // the mouse reads the same thing in the tooltip
    expect(button.getAttribute('title')).toBe('Conflict: this day holds two kinds of time at once.')
  })

  it('names the conflict of a cell in Russian too', async () => {
    useUiLocaleStore.getState().setLocaleTransient('ru')
    try {
      clientMock.get.mockImplementation(async (path: string) => {
        const m = path.match(/\/timesheets\/(\d{4})\/(\d{1,2})/)
        if (m) {
          if (path.endsWith('/history')) return { items: [] }
          const sheet = sheetFor(Number(m[1]), Number(m[2]))
          const cell = sheet.rows[0].cells[4]
          cell.conflict = true
          cell.kind = 'sick_leave'
          cell.kinds = ['sick_leave', 'overtime']
          cell.code = 'Б'
          cell.hours = null
          return sheet
        }
        return {}
      })
      renderPage()
      await screen.findByText('Invented Person One')

      const button = screen.getByTestId('hr-timesheet-cell-0-5')
      expect(button.querySelector('.sr-only')?.textContent).toBe('Конфликт')
      expect(button.getAttribute('title')).toBe('Конфликт: в этот день одновременно два вида времени.')
    } finally {
      useUiLocaleStore.getState().setLocaleTransient(null)
    }
  })

  it('names the month and the weekday of a day in the language of the screen', async () => {
    fakeServer()
    const { container } = renderPage()
    await screen.findByText('Invented Person One')

    // The screen replaces its toolbar while the month it shows is loading, so a select is read again
    // before every change: a change on a node that is no longer on the page changes nothing, and the
    // grid would then show the year the screen opened with instead of the year that was picked.
    const select = async (name: string): Promise<HTMLSelectElement> => {
      const found = await waitFor(() => {
        const el = container.querySelector(`select[name="${name}"]`) as HTMLSelectElement | null
        expect(el).not.toBeNull()
        return el
      })
      return found as HTMLSelectElement
    }
    const monthName = (): string | null => {
      const el = container.querySelector('select[name="hr-timesheet-month"]') as HTMLSelectElement | null
      return el === null ? null : el.selectedOptions[0].textContent
    }

    // the month select shows the NAME of the month, never its number
    fireEvent.change(await select('hr-timesheet-month'), { target: { value: '2' } })
    await waitFor(() => expect(monthName()).toBe('February'))
    fireEvent.change(await select('hr-timesheet-month'), { target: { value: '6' } })
    await waitFor(() => expect(monthName()).toBe('June'))

    // February of the year the screen offers (the last of its years): the header of every day carries
    // the number of the day and the letter of its weekday, never the name of a weekday
    const year = await select('hr-timesheet-year')
    const thisYear = year.options[year.options.length - 1].value
    fireEvent.change(year, { target: { value: thisYear } })
    fireEvent.change(await select('hr-timesheet-month'), { target: { value: '2' } })
    // the screen is asked for the year and the month that were picked: the header belongs to them
    await waitFor(() =>
      expect(
        clientMock.get.mock.calls.map((call) => String(call[0] as string)),
      ).toContain(`${SHEET_PATH}/${thisYear}/2`),
    )
    const headers = await screen.findAllByText(/^\d{1,2} [A-ZА-Я]$/)
    expect(headers.length).toBeGreaterThan(20)
    expect(headers.every((h) => /^\d{1,2} [SMTWFS]$/.test(h.textContent ?? ''))).toBe(true)
    // the first day of the month carries the letter of ITS weekday
    const first = new Date(Date.UTC(Number(thisYear), 1, 1)).getUTCDay()
    expect(headers[0].textContent).toBe(`1 ${['S', 'M', 'T', 'W', 'T', 'F', 'S'][first]}`)
  })

  it('names the month and the weekday of a day in Russian too', async () => {
    useUiLocaleStore.getState().setLocaleTransient('ru')
    try {
      fakeServer()
      const { container } = renderPage()
      await screen.findByText('Invented Person One')

      const month = container.querySelector('select[name="hr-timesheet-month"]') as HTMLSelectElement
      fireEvent.change(month, { target: { value: '2' } })
      expect(month.selectedOptions[0].textContent).toBe('февраль')

      const headers = await screen.findAllByText(/^\d{1,2} [А-Я]$/)
      expect(headers.length).toBeGreaterThan(20)
      expect(headers.every((h) => /^\d{1,2} [ВПСЧ]$/.test(h.textContent ?? ''))).toBe(true)
    } finally {
      useUiLocaleStore.getState().setLocaleTransient(null)
    }
  })

  it('corrects a cell with a reason and the server is asked for the correction', async () => {
    fakeServer()
    renderPage()
    await openThirdCell()

    fireEvent.change(screen.getByLabelText('Kind of time'), { target: { value: 'sick_leave' } })
    fireEvent.change(screen.getByLabelText('Reason'), { target: { value: 'Doctors note' } })
    fireEvent.click(screen.getByTestId('hr-timesheet-cell-dialog-confirm'))

    await waitFor(() => expect(clientMock.post).toHaveBeenCalledTimes(1))
    const [path, body] = clientMock.post.mock.calls[0]
    expect(path).toBe(`${MONTH_PATH}/corrections`)
    expect(body).toEqual({
      card_id: CARD,
      date: THIRD_DAY,
      kind: 'sick_leave',
      hours: null,
      reason: 'Doctors note',
    })
    expect(await screen.findByText('The correction is saved.')).toBeInTheDocument()
  })

  it('writes the day of the cell in the date format of the language, never as the raw value', async () => {
    useUiLocaleStore.getState().setLocaleTransient('ru')
    try {
      fakeServer()
      renderPage()
      await screen.findByText('Invented Person One')
      fireEvent.click(screen.getByTestId('hr-timesheet-cell-0-3'))

      expect(await screen.findByText(`Ячейка за ${formatDate(THIRD_DAY, undefined, 'ru')}`)).toBeInTheDocument()
      expect(screen.queryByText(`Ячейка за ${THIRD_DAY}`)).toBeNull()
    } finally {
      useUiLocaleStore.getState().setLocaleTransient(null)
    }
  })

  it('takes hours only for a kind that takes them', async () => {
    fakeServer()
    renderPage()
    await openThirdCell()

    fireEvent.change(screen.getByLabelText('Kind of time'), { target: { value: 'sick_leave' } })
    expect(screen.queryByLabelText('Hours')).not.toBeInTheDocument()
    fireEvent.change(screen.getByLabelText('Kind of time'), { target: { value: 'worked_day' } })
    fireEvent.change(screen.getByLabelText('Hours'), { target: { value: '6' } })
    fireEvent.change(screen.getByLabelText('Reason'), { target: { value: 'Left early' } })
    fireEvent.click(screen.getByTestId('hr-timesheet-cell-dialog-confirm'))

    await waitFor(() => expect(clientMock.post).toHaveBeenCalledTimes(1))
    expect(clientMock.post.mock.calls[0][1]).toMatchObject({ kind: 'worked_day', hours: '6' })
  })

  it('forgets the refusal of one cell when another cell is opened', async () => {
    fakeServer({
      onPost: () => {
        throw problem(422, 'day_outside_employment')
      },
    })
    renderPage()
    await openThirdCell()

    fireEvent.change(screen.getByLabelText('Reason'), { target: { value: 'A reason' } })
    fireEvent.click(screen.getByTestId('hr-timesheet-cell-dialog-confirm'))
    expect(await screen.findByText('This day is outside the employment of the employee.')).toBeInTheDocument()

    fireEvent.click(screen.getByTestId('hr-timesheet-cell-0-4'))
    await waitFor(() =>
      expect(screen.queryByText('This day is outside the employment of the employee.')).not.toBeInTheDocument(),
    )
  })

  it('lists every warning that refuses the close in the confirmation', async () => {
    clientMock.get.mockImplementation(async (path: string) => {
      const m = path.match(/\/timesheets\/(\d{4})\/(\d{1,2})/)
      if (!m) return {}
      const sheet = sheetFor(Number(m[1]), Number(m[2]))
      sheet.warnings.kinds_without_code.push('sick_leave')
      sheet.warnings.calendar_missing = true
      return sheet
    })
    renderPage()
    await screen.findByText('Invented Person One')

    fireEvent.click(screen.getByTestId('hr-timesheet-close'))
    const dialog = await screen.findByTestId('hr-timesheet-close-dialog')
    expect(dialog).toHaveTextContent('These kinds have no code in the codes table: Sick leave.')
    expect(dialog).toHaveTextContent('The working calendar of KZ does not cover this year.')
  })

  it('shows who, which day and old and new value of a correction in the history', async () => {
    clientMock.get.mockImplementation(async (path: string) => {
      const m = path.match(/\/timesheets\/(\d{4})\/(\d{1,2})/)
      if (!m) return {}
      if (path.endsWith('/history')) {
        const sick = { kind: 'sick_leave' }
        return {
          items: [
            { event: 'correction', actor_id: 'x', at: '2026-12-02T10:00:00Z', card_id: CARD, date: '2026-11-03', reason: 'r1', old: { kind: 'worked_day', hours: '6' }, new: sick },
            { event: 'correction_removed', actor_id: 'x', at: '2026-12-03T10:00:00Z', card_id: CARD, date: '2026-11-04', old: sick },
          ],
        }
      }
      return sheetFor(Number(m[1]), Number(m[2]))
    })
    renderPage()
    await screen.findByText('Invented Person One')

    fireEvent.click(screen.getByText('History'))
    const [corrected, removed] = await screen.findAllByTestId('hr-timesheet-history-line')
    const day = (iso: string) => formatDate(iso, undefined, 'en')
    expect(corrected).toHaveTextContent(`Invented Person One, ${day('2026-11-03')}: Worked day, 6 h → Sick leave`)
    expect(removed).toHaveTextContent(`Invented Person One, ${day('2026-11-04')}: Sick leave → computed value`)
  })

  it('names the missing reason under the field and sends nothing', async () => {
    fakeServer()
    renderPage()
    await openThirdCell()

    fireEvent.click(screen.getByTestId('hr-timesheet-cell-dialog-confirm'))
    expect(await screen.findByText('Write a reason.')).toBeInTheDocument()
    expect(clientMock.post).not.toHaveBeenCalled()

    fireEvent.change(screen.getByLabelText('Reason'), { target: { value: 'A reason' } })
    expect(screen.queryByText('Write a reason.')).not.toBeInTheDocument()
  })

  it('shows the refusal when "back to computed" fails', async () => {
    fakeServer()
    clientMock.get.mockImplementation(async (path: string) => {
      const m = path.match(/\/timesheets\/(\d{4})\/(\d{1,2})/)
      if (!m) return {}
      const sheet = sheetFor(Number(m[1]), Number(m[2]))
      sheet.rows[0].cells[2].correction_id = CORRECTION
      return sheet
    })
    clientMock.delete.mockRejectedValue(problem(422, 'timesheet_month_closed'))
    renderPage()
    await openThirdCell()

    fireEvent.click(screen.getByTestId('hr-timesheet-uncorrect'))
    expect(await screen.findByText('The month is closed. Reopen it with a reason first.')).toBeInTheDocument()
  })

  it('removes the correction of the cell with the id the sheet carries', async () => {
    fakeServer()
    clientMock.get.mockImplementation(async (path: string) => {
      const m = path.match(/\/timesheets\/(\d{4})\/(\d{1,2})/)
      if (m) {
        if (path.endsWith('/history')) return { items: [] }
        const sheet = sheetFor(Number(m[1]), Number(m[2]))
        sheet.rows[0].cells[2].source = 'correction'
        sheet.rows[0].cells[2].kind = 'sick_leave'
        sheet.rows[0].cells[2].correction_id = CORRECTION
        return sheet
      }
      return {}
    })
    renderPage()
    await openThirdCell()

    // a corrected cell says so: it is not "computed from the calendar"
    expect(screen.getByText(/corrected by hand/)).toBeInTheDocument()
    expect(screen.queryByText(/is computed from the calendar/)).not.toBeInTheDocument()
    fireEvent.click(screen.getByTestId('hr-timesheet-uncorrect'))
    await waitFor(() => expect(clientMock.delete).toHaveBeenCalledTimes(1))
    expect(clientMock.delete.mock.calls[0][0]).toBe(`${MONTH_PATH}/corrections/${CORRECTION}`)
    expect(await screen.findByText('The correction is removed. The cell is computed again.')).toBeInTheDocument()
  })

  it('closes the month: the dialog posts to /close', async () => {
    fakeServer()
    renderPage()
    await screen.findByText('Invented Person One')

    fireEvent.click(screen.getByTestId('hr-timesheet-close'))
    fireEvent.click(screen.getByTestId('hr-timesheet-close-dialog-confirm'))

    await waitFor(() => expect(clientMock.post).toHaveBeenCalledTimes(1))
    expect(clientMock.post.mock.calls[0][0]).toBe(`${MONTH_PATH}/close`)
  })

  it('reopens a closed month with a reason and the reason is asked for', async () => {
    fakeServer({ state: 'closed' })
    renderPage()
    expect(await screen.findByText('The month is closed. Reopen it with a reason to change anything.')).toBeInTheDocument()

    fireEvent.click(screen.getByTestId('hr-timesheet-reopen'))
    const reopen = screen.getByTestId('hr-timesheet-reopen-dialog-confirm')
    fireEvent.click(reopen)
    expect(await screen.findByText('Write a reason.')).toBeInTheDocument()
    expect(clientMock.post).not.toHaveBeenCalled()

    fireEvent.change(screen.getByLabelText('Reason'), { target: { value: 'A wrong day' } })
    fireEvent.click(reopen)

    await waitFor(() => expect(clientMock.post).toHaveBeenCalledTimes(1))
    expect(clientMock.post.mock.calls[0][0]).toBe(`${MONTH_PATH}/reopen`)
    expect(clientMock.post.mock.calls[0][1]).toEqual({ reason: 'A wrong day' })
  })

  it('shows the banner of the load error with the retry when the month cannot be read', async () => {
    clientMock.get.mockImplementation(async (path: string) => {
      if (path.endsWith('/history')) return { items: [] }
      throw { status: 500, message: 'x', code: '500' }
    })
    renderPage()

    expect(await screen.findByText('The timesheet of this month could not be loaded.')).toBeInTheDocument()
    expect(screen.getByText('Try again')).toBeInTheDocument()
    // the grid is not drawn: there is nothing to correct
    expect(screen.queryByTestId('hr-timesheet-cell-0-3')).not.toBeInTheDocument()
    // a month that could not be read cannot be closed: no dead button in the header
    expect(screen.queryByTestId('hr-timesheet-close')).not.toBeInTheDocument()
  })

  it('shows the refusal of the server in the dialog of the cell', async () => {
    fakeServer({
      onPost: (path) => (path.endsWith('/corrections') ? (() => { throw problem(422, 'timesheet_month_closed') })() : undefined),
    })
    renderPage()
    await openThirdCell()

    fireEvent.change(screen.getByLabelText('Kind of time'), { target: { value: 'sick_leave' } })
    fireEvent.change(screen.getByLabelText('Reason'), { target: { value: 'A reason' } })
    fireEvent.click(screen.getByTestId('hr-timesheet-cell-dialog-confirm'))

    expect(
      await screen.findByText('The month is closed. Reopen it with a reason first.'),
    ).toBeInTheDocument()
  })

  it('prints the sheet of the month and the empty form as PDF or Word, in Russian or Kazakh', async () => {
    fakeServer()
    clientMock.getBlob.mockResolvedValue({ blob: new Blob(['x']), contentDisposition: null })
    renderPage()
    await screen.findByText('Invented Person One')

    fireEvent.click(screen.getByTestId('hr-timesheet-print'))
    fireEvent.click(screen.getByTestId('hr-timesheet-print-filled-pdf-ru'))
    await waitFor(() => expect(saveBlobMock).toHaveBeenCalledTimes(1))
    expect(clientMock.getBlob).toHaveBeenLastCalledWith(`${MONTH_PATH}/print`, { format: 'pdf', lang: 'ru' })
    expect(saveBlobMock.mock.calls[0][1]).toBe(`hr_timesheet-${YEAR}-${MONTH}.pdf`)

    fireEvent.click(screen.getByTestId('hr-timesheet-print'))
    fireEvent.click(screen.getByTestId('hr-timesheet-print-empty-docx-kk'))
    await waitFor(() => expect(saveBlobMock).toHaveBeenCalledTimes(2))
    expect(clientMock.getBlob).toHaveBeenLastCalledWith(`${SHEET_PATH}/print-empty`, {
      year: YEAR,
      month: MONTH,
      format: 'docx',
      lang: 'kk',
    })
  })

  it('says that the form could not be prepared when the print is refused', async () => {
    fakeServer()
    clientMock.getBlob.mockRejectedValue(problem(422, 'print_not_available'))
    renderPage()
    await screen.findByText('Invented Person One')
    fireEvent.click(screen.getByTestId('hr-timesheet-print'))
    fireEvent.click(screen.getByTestId('hr-timesheet-print-filled-pdf-kk'))
    expect(await screen.findByText('The form could not be prepared.')).toBeInTheDocument()
    expect(saveBlobMock).not.toHaveBeenCalled()
  })

  it('says that nobody works in the month when the sheet has no rows', async () => {
    fakeServer()
    clientMock.get.mockImplementation(async (path: string) => {
      const m = path.match(/\/timesheets\/(\d{4})\/(\d{1,2})/)
      if (m) {
        if (path.endsWith('/history')) return { items: [] }
        return { ...sheetFor(Number(m[1]), Number(m[2])), rows: [] }
      }
      return {}
    })
    renderPage()
    expect(await screen.findByText('Nobody works in this month')).toBeInTheDocument()
    // the empty sheet draws no day columns, so the message stays in view
    expect(screen.queryByRole('columnheader', { name: /^1 / })).not.toBeInTheDocument()
  })

  it('shows the close and the reopen with their reason in the history', async () => {
    fakeServer()
    clientMock.get.mockImplementation(async (path: string) => {
      const m = path.match(/\/timesheets\/(\d{4})\/(\d{1,2})/)
      if (m) {
        if (path.endsWith('/history')) {
          return {
            items: [
              { event: 'close', actor_id: '7b6f2c1e-0d1a-4c55-9a3e-1f0e2d3c4b5a', actor_display_name: 'Invented Officer', at: '2026-12-02T10:00:00Z' },
              { event: 'reopen', actor_id: 'b2a1d9e4-5c33-4f21-8a90-6e7d8c9b0a12', actor_display_name: null, at: '2026-12-03T10:00:00Z', reason: 'A wrong day' },
            ],
          }
        }
        return sheetFor(Number(m[1]), Number(m[2]))
      }
      return {}
    })
    renderPage()
    await screen.findByText('Invented Person One')

    fireEvent.click(screen.getByText('History'))
    expect(await screen.findByText(/The month was closed\./)).toBeInTheDocument()
    expect(screen.getByText(/The month was reopened\./)).toBeInTheDocument()
    expect(screen.getByText(/A wrong day/)).toBeInTheDocument()
    // owner checklist 5: the person by name (a dash when unknown) and a formatted time, never the raw values
    const [closeLine, reopenLine] = screen.getAllByTestId('hr-timesheet-history-line')
    expect(closeLine).toHaveTextContent(formatDateTime('2026-12-02T10:00:00Z', undefined, 'en'))
    expect(closeLine).toHaveTextContent('Invented Officer')
    expect(reopenLine).toHaveTextContent('· —')
    for (const line of [closeLine!, reopenLine!]) {
      expect(line.textContent).not.toMatch(/[0-9a-f]{8}-[0-9a-f]{4}-/)
      expect(line.textContent).not.toMatch(/T\d\d:\d\d:\d\dZ/)
    }
  })
})
