// @vitest-environment jsdom
/** BP-MAINTENANCE-28 (M-8) screen part (REQ-923 part 3): the meters of an equipment card and the entry of one
 *  reading. The tab shows to a holder of the narrow atom only; the server refuses a lower value with its own
 *  reason and the screen shows it in words. */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, screen, waitFor } from '@testing-library/react'
import { API, READ_ONLY, bodiesOf, renderMaintenance, type ClientMock } from './maintenanceTestKit'
import type { AccessState } from '@/auth/access/types'
import { choose, openPicker, shownRows } from './maintenancePickerDriver'

expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid-m' }, isAuthenticated: true }),
}))
const clientMock = vi.hoisted(() => ({ post: vi.fn(), patch: vi.fn(), get: vi.fn(), getBlob: vi.fn() }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))
const client = clientMock as unknown as ClientMock

const TECHNICIAN: AccessState = {
  status: 'ready',
  info: {
    roles: [],
    platform_tenant: false,
    permissions: ['MaintenanceRead', 'MaintenanceMeterReadingEnter'],
  },
}

const CARD = { id: 'c-1', inventory_number: 'FA-1', name: 'Press machine' }

const METERS = {
  card: CARD,
  meters: [
    {
      id: 'm-1',
      asset_card_id: 'c-1',
      code: 'HOURS',
      name: 'Run hours',
      unit: 'h',
      active: true,
      created_at: '2026-12-01T09:00:00Z',
      last: { value: '120', read_at: '2026-12-20T08:00:00Z', read_by: 'u-1', read_by_name: 'Aliya', correction: false },
    },
    {
      id: 'm-2',
      asset_card_id: 'c-1',
      code: 'KM',
      name: null,
      unit: 'km',
      active: true,
      created_at: '2026-12-01T09:00:00Z',
      last: null,
    },
  ],
}

const PLAN = { card_id: 'c-1', class: null, combine_mode: 'absorb', works: [], due: [] }

/** The zone of the tenant: the wall clock of the date field and the moment of the reading belong to it. A zone
 *  with a fixed offset (no summer time), so the assertion does not depend on the season. */
const TENANT_ZONE = 'Asia/Tokyo'

/** The refusal the server answers for a value below the last one (the reason travels in the problem body). */
const REFUSED_LOWER_VALUE = { status: 422, details: { reason: 'value_below_last' } }

function serve(meters: unknown = METERS, refusal?: unknown, zonePending = false) {
  client.get.mockImplementation(async (path: string) => {
    if (path === '/api/v1/me/modules') return { installed_modules: [{ module_id: 'maintenance', version: '1.0.0' }] }
    if (path === '/api/v1/tenant/settings') {
      // The settings of the tenant never answer: the zone of the tenant stays unknown.
      if (zonePending) return new Promise<never>(() => {})
      return { tenant_id: 'tid-m', app_name: null, timezone: TENANT_ZONE }
    }
    if (path === `${API}/cards/c-1/plan`) return PLAN
    if (path === `${API}/cards/c-1/meters`) return meters
    return { rows: [], next_cursor: null }
  })
  client.post.mockImplementation(async (path: string) => {
    if (path === `${API}/meters/m-1/readings` || path === `${API}/meters/m-2/readings`) {
      if (refusal !== undefined) throw refusal
      return {
        id: 'rd-1',
        meter_id: 'm-1',
        value: '130',
        read_at: '2026-12-22T09:00:00Z',
        read_by: 'u-2',
        read_by_name: 'Aliya',
        note: null,
        correction: false,
        previous_value: '120',
        created_at: '2026-12-22T09:00:00Z',
      }
    }
    return {}
  })
}

/** Opens the tab with the meters and waits for the list. */
async function openMetersTab() {
  fireEvent.click(await screen.findByRole('tab', { name: 'Meters' }))
  return screen.findByTestId('meters-table')
}

/** Types a moment into the field of the reading: the date and the time, in the format of the UI language. */
function typeReadAt(date: string, time: string) {
  fireEvent.change(screen.getByLabelText('Read at, date'), { target: { value: date } })
  fireEvent.change(screen.getByLabelText('Read at, time'), { target: { value: time } })
}

describe('the meters of an equipment card', () => {
  beforeEach(() => {
    vi.clearAllMocks()
  })
  afterEach(() => cleanup())

  it('shows the tab with the meters to a holder of the reading atom only', async () => {
    serve()
    const { unmount } = renderMaintenance('/admin/maintenance/plan/c-1', READ_ONLY)
    await screen.findByTestId('plan-empty')
    expect(screen.queryByRole('tab', { name: 'Meters' })).toBeNull()
    unmount()

    serve()
    renderMaintenance('/admin/maintenance/plan/c-1', TECHNICIAN)
    expect(await screen.findByRole('tab', { name: 'Meters' })).toBeInTheDocument()
  })

  it('shows every meter with its unit, the last value, the date and the who', async () => {
    serve()
    renderMaintenance('/admin/maintenance/plan/c-1', TECHNICIAN)
    const table = await openMetersTab()
    const rows = table.querySelectorAll('[data-testid="meters-row"]')
    expect(rows).toHaveLength(2)
    expect(rows[0]).toHaveTextContent('HOURS')
    expect(rows[0]).toHaveTextContent('Run hours')
    expect(rows[0]).toHaveTextContent('h')
    expect(rows[0]).toHaveTextContent('120')
    expect(rows[0]).toHaveTextContent('Aliya')
    // a meter without a reading shows no value, no date and no name (never a raw id)
    expect(rows[1]).toHaveTextContent('No reading yet')
    expect(rows[1]).not.toHaveTextContent('u-')
  })

  it('shows the code of the meter in the mono style and the name of the counter in the normal one', async () => {
    serve()
    renderMaintenance('/admin/maintenance/plan/c-1', TECHNICIAN)
    const table = await openMetersTab()
    const row = table.querySelectorAll('[data-testid="meters-row"]')[0]
    const cell = row.querySelectorAll('td')[0]
    const code = cell.querySelector('span.mono')
    expect(code).not.toBeNull()
    expect(code).toHaveTextContent('HOURS')
    // the name of the counter is not in the mono style: only the code is
    expect(code?.textContent).not.toContain('Run hours')
    expect(cell).toHaveTextContent('Run hours')
  })

  it('names the unit of the meter in the picker, so a person knows it before typing the value', async () => {
    serve()
    renderMaintenance('/admin/maintenance/plan/c-1', TECHNICIAN)
    await openMetersTab()
    await openPicker('meters-picker')
    // the option of the meter carries its unit next to its name ('Run hours (h)'); the code stays small
    await waitFor(() => expect(shownRows('meters-picker')).toContain('Run hours (h)–HOURS'))
  })

  it('the meter of the reading is required: the field has no cross and carries the mark', async () => {
    serve()
    renderMaintenance('/admin/maintenance/plan/c-1', TECHNICIAN)
    await openMetersTab()
    await choose('meters-picker', 'm-2')
    // A required field has no cross: another meter replaces the old one. A cross would put the FIRST meter
    // back, and the reading would go to a meter the technician did not choose.
    expect(screen.queryByTestId('meters-picker-clear')).toBeNull()
    // the mark of a required field stands on the label and in the tree of the screen reader
    expect(screen.getByTestId('meters-picker-input')).toHaveAttribute('aria-required', 'true')
  })

  it('shows the placeholder of a meter without a reading in the normal style', async () => {
    serve()
    renderMaintenance('/admin/maintenance/plan/c-1', TECHNICIAN)
    const table = await openMetersTab()
    const rows = table.querySelectorAll('[data-testid="meters-row"]')
    const cells = rows[1].querySelectorAll('td')
    expect(cells[2]).toHaveTextContent('No reading yet')
    expect(cells[2]).not.toHaveClass('mono')
    expect(cells[3]).not.toHaveClass('mono')
    // a meter that HAS a reading keeps the mono style of the value and of the date
    const read = rows[0].querySelectorAll('td')
    expect(read[2]).toHaveClass('mono')
    expect(read[3]).toHaveClass('mono')
  })

  it('shows the date of the reading in the mono style of a table (never wrapped)', async () => {
    serve()
    renderMaintenance('/admin/maintenance/plan/c-1', TECHNICIAN)
    const table = await openMetersTab()
    const row = table.querySelectorAll('[data-testid="meters-row"]')[0]
    const dateCell = Array.from(row.querySelectorAll('td')).find((cell) =>
      /^\d{4}-\d{2}-\d{2} \d{2}:\d{2}$/.test(cell.textContent ?? ''),
    )
    expect(dateCell).toBeDefined()
    expect(dateCell).toHaveClass('mono')
  })

  it('shows the empty state when the equipment has no meter yet', async () => {
    serve({ card: CARD, meters: [] })
    renderMaintenance('/admin/maintenance/plan/c-1', TECHNICIAN)
    fireEvent.click(await screen.findByRole('tab', { name: 'Meters' }))
    expect(await screen.findByTestId('meters-empty')).toBeInTheDocument()
  })

  it('enters ONE reading: the body carries exactly the keys of the route', async () => {
    serve()
    renderMaintenance('/admin/maintenance/plan/c-1', TECHNICIAN)
    await openMetersTab()
    fireEvent.change(screen.getByTestId('meters-value'), { target: { value: '130' } })
    fireEvent.click(screen.getByTestId('meters-submit'))
    await waitFor(() => expect(bodiesOf(client, `${API}/meters/m-1/readings`)).toHaveLength(1))
    const body = bodiesOf(client, `${API}/meters/m-1/readings`)[0]
    expect(Object.keys(body).sort()).toEqual(['idempotency_key', 'value'])
    expect(body['value']).toBe('130')
    expect(String(body['idempotency_key'])).not.toBe('')
  })

  it('stamps the reading with the moment of the entry when the field of the moment is left empty', async () => {
    serve()
    renderMaintenance('/admin/maintenance/plan/c-1', TECHNICIAN)
    await openMetersTab()
    fireEvent.change(screen.getByTestId('meters-value'), { target: { value: '130' } })
    fireEvent.click(screen.getByTestId('meters-submit'))
    await waitFor(() => expect(bodiesOf(client, `${API}/meters/m-1/readings`)).toHaveLength(1))
    const body = bodiesOf(client, `${API}/meters/m-1/readings`)[0]
    // No moment is sent: the server takes the moment of the entry. The screen never freezes a "now" of its own
    // (a page left open an hour would stamp the reading an hour early, in the wrong zone besides).
    expect(body['read_at']).toBeUndefined()
    expect(Object.keys(body).sort()).toEqual(['idempotency_key', 'value'])
  })

  it('refuses a lower value with the plain message of the server', async () => {
    serve(METERS, REFUSED_LOWER_VALUE)
    renderMaintenance('/admin/maintenance/plan/c-1', TECHNICIAN)
    await openMetersTab()
    fireEvent.change(screen.getByTestId('meters-value'), { target: { value: '90' } })
    fireEvent.click(screen.getByTestId('meters-submit'))
    const error = await screen.findByTestId('meters-error')
    expect(error).toHaveTextContent('lower than the last reading')
    // the raw reason never reaches the screen
    expect(error).not.toHaveTextContent('value_below_last')
  })

  it('refuses a value that is not a number before the call', async () => {
    serve()
    renderMaintenance('/admin/maintenance/plan/c-1', TECHNICIAN)
    await openMetersTab()
    fireEvent.change(screen.getByTestId('meters-value'), { target: { value: 'abc' } })
    fireEvent.click(screen.getByTestId('meters-submit'))
    expect(await screen.findByText('The value must be a number with at most three decimals.')).toBeInTheDocument()
    expect(bodiesOf(client, `${API}/meters/m-1/readings`)).toHaveLength(0)
  })

  it('takes a comma as the decimal separator, the way the keypad of ru and kk writes it', async () => {
    serve()
    renderMaintenance('/admin/maintenance/plan/c-1', TECHNICIAN)
    await openMetersTab()
    fireEvent.change(screen.getByTestId('meters-value'), { target: { value: '130,5' } })
    fireEvent.click(screen.getByTestId('meters-submit'))
    await waitFor(() => expect(bodiesOf(client, `${API}/meters/m-1/readings`)).toHaveLength(1))
    const body = bodiesOf(client, `${API}/meters/m-1/readings`)[0]
    // the comma of the keypad becomes the point of the route (the phone sheet does the same)
    expect(body['value']).toBe('130.5')
  })

  it('sends the moment the technician set, read in the zone of the tenant and not in the zone of the browser', async () => {
    serve()
    renderMaintenance('/admin/maintenance/plan/c-1', TECHNICIAN)
    await openMetersTab()
    fireEvent.change(screen.getByTestId('meters-value'), { target: { value: '130' } })
    typeReadAt('2026-12-20', '18:30')
    fireEvent.click(screen.getByTestId('meters-submit'))
    await waitFor(() => expect(bodiesOf(client, `${API}/meters/m-1/readings`)).toHaveLength(1))
    const body = bodiesOf(client, `${API}/meters/m-1/readings`)[0]
    // the wall clock of the field is the tenant's: 18:30 in Tokyo is 09:30 UTC
    expect(body['read_at']).toBe('2026-12-20T18:30:00+09:00')
  })

  it('refuses a date that does not exist instead of stamping the reading with now', async () => {
    serve()
    renderMaintenance('/admin/maintenance/plan/c-1', TECHNICIAN)
    await openMetersTab()
    fireEvent.change(screen.getByTestId('meters-value'), { target: { value: '130' } })
    fireEvent.change(screen.getByLabelText('Read at, date'), { target: { value: '2026-11-31' } })
    fireEvent.click(screen.getByTestId('meters-submit'))
    // the field says why, and nothing is sent: a reading is never stamped with now behind the technician's back
    expect(await screen.findByText(/the date does not exist/)).toBeInTheDocument()
    expect(bodiesOf(client, `${API}/meters/m-1/readings`)).toHaveLength(0)
  })

  it('refuses a half-filled date and time instead of stamping the reading with now', async () => {
    serve()
    renderMaintenance('/admin/maintenance/plan/c-1', TECHNICIAN)
    await openMetersTab()
    fireEvent.change(screen.getByTestId('meters-value'), { target: { value: '130' } })
    fireEvent.change(screen.getByLabelText('Read at, date'), { target: { value: '2026-12-20' } })
    fireEvent.click(screen.getByTestId('meters-submit'))
    expect(await screen.findByText(/the date and the time are both needed/)).toBeInTheDocument()
    expect(bodiesOf(client, `${API}/meters/m-1/readings`)).toHaveLength(0)
  })

  it('shows the message of a half-filled moment only after the field is left or the form is sent', async () => {
    serve()
    renderMaintenance('/admin/maintenance/plan/c-1', TECHNICIAN)
    await openMetersTab()
    fireEvent.change(screen.getByTestId('meters-value'), { target: { value: '130' } })
    const date = screen.getByLabelText('Read at, date')
    fireEvent.change(date, { target: { value: '2026-12-20' } })
    // a date that is typed is not a refusal yet: the user may still be typing the time
    expect(screen.queryByText(/the date and the time are both needed/)).toBeNull()
    // the field is left: now the field says what is missing
    fireEvent.blur(date)
    expect(await screen.findByText(/the date and the time are both needed/)).toBeInTheDocument()
    // and the entry is still not sent: a half-filled pair is no moment
    fireEvent.click(screen.getByTestId('meters-submit'))
    expect(bodiesOf(client, `${API}/meters/m-1/readings`)).toHaveLength(0)
  })

  it('drops the refusal of the server when the moment of the entry changes', async () => {
    serve(METERS, REFUSED_LOWER_VALUE)
    renderMaintenance('/admin/maintenance/plan/c-1', TECHNICIAN)
    await openMetersTab()
    fireEvent.change(screen.getByTestId('meters-value'), { target: { value: '90' } })
    fireEvent.click(screen.getByTestId('meters-submit'))
    expect(await screen.findByTestId('meters-error')).toBeInTheDocument()
    // the moment changes: the refusal of the last entry is about the values that were sent, and the moment
    // is one of them
    typeReadAt('2026-12-20', '18:30')
    await waitFor(() => expect(screen.queryByTestId('meters-error')).toBeNull())
  })

  it('keeps the button of the entry in its loading state while the entry is in flight', async () => {
    serve()
    // The reading never answers: the request is in flight while the technician changes the form.
    client.post.mockImplementation(async (path: string) => {
      if (path === `${API}/meters/m-1/readings`) return new Promise<never>(() => {})
      return {}
    })
    renderMaintenance('/admin/maintenance/plan/c-1', TECHNICIAN)
    await openMetersTab()
    fireEvent.change(screen.getByTestId('meters-value'), { target: { value: '130' } })
    fireEvent.click(screen.getByTestId('meters-submit'))
    await waitFor(() => expect(screen.getByTestId('meters-submit')).toBeDisabled())
    // the value changes while the entry is in flight: the button keeps its loading state, so a second submit
    // is not possible
    fireEvent.change(screen.getByTestId('meters-value'), { target: { value: '131' } })
    expect(screen.getByTestId('meters-submit')).toBeDisabled()
  })

  it('refuses the entry while the time zone of the company is not known', async () => {
    serve(METERS, undefined, true)
    renderMaintenance('/admin/maintenance/plan/c-1', TECHNICIAN)
    await openMetersTab()
    fireEvent.change(screen.getByTestId('meters-value'), { target: { value: '130' } })
    typeReadAt('2026-12-20', '18:30')
    fireEvent.click(screen.getByTestId('meters-submit'))
    // the zone of the tenant is not a guess: without it the wall clock of the field cannot become an instant
    expect(await screen.findByText(/time zone of the company is not known/)).toBeInTheDocument()
    expect(bodiesOf(client, `${API}/meters/m-1/readings`)).toHaveLength(0)
  })

  it('drops the refusal of the server when the value of the entry changes', async () => {
    serve(METERS, REFUSED_LOWER_VALUE)
    renderMaintenance('/admin/maintenance/plan/c-1', TECHNICIAN)
    await openMetersTab()
    fireEvent.change(screen.getByTestId('meters-value'), { target: { value: '90' } })
    fireEvent.click(screen.getByTestId('meters-submit'))
    expect(await screen.findByTestId('meters-error')).toBeInTheDocument()
    // the value changes: the refusal of the last entry does not belong to the next one
    fireEvent.change(screen.getByTestId('meters-value'), { target: { value: '95' } })
    await waitFor(() => expect(screen.queryByTestId('meters-error')).toBeNull())
  })

  it('shows the moment of the last reading in the zone of the tenant', async () => {
    serve()
    renderMaintenance('/admin/maintenance/plan/c-1', TECHNICIAN)
    const table = await openMetersTab()
    const row = table.querySelectorAll('[data-testid="meters-row"]')[0]
    const cells = row.querySelectorAll('td')
    // 08:00 UTC is 17:00 in Tokyo: the cell shows the time of the tenant, not of the browser
    expect(cells[3]).toHaveTextContent('2026-12-20 17:00')
  })

  it('marks a correction with the flag and a note, and refuses a correction without a note', async () => {
    serve()
    renderMaintenance('/admin/maintenance/plan/c-1', TECHNICIAN)
    await openMetersTab()
    fireEvent.change(screen.getByTestId('meters-value'), { target: { value: '90' } })
    // a correction without a note is not sent at all (the server refuses exactly that case)
    fireEvent.click(screen.getByTestId('meters-correction'))
    fireEvent.click(screen.getByTestId('meters-submit'))
    expect(await screen.findByText('A correction needs a note: say what it corrects.')).toBeInTheDocument()
    expect(bodiesOf(client, `${API}/meters/m-1/readings`)).toHaveLength(0)

    // with a note the entry goes with the flag (the server accepts a lower value only as a correction)
    fireEvent.change(screen.getByTestId('meters-note'), { target: { value: 'the meter was read wrong' } })
    fireEvent.click(screen.getByTestId('meters-submit'))
    await waitFor(() => expect(bodiesOf(client, `${API}/meters/m-1/readings`)).toHaveLength(1))
    const body = bodiesOf(client, `${API}/meters/m-1/readings`)[0]
    expect(body['correction']).toBe(true)
    expect(body['note']).toBe('the meter was read wrong')
    expect(body['value']).toBe('90')
  })

  it('measures the note in bytes, shows no count, and a note over the cap is said at the field while Save waits', async () => {
    serve()
    renderMaintenance('/admin/maintenance/plan/c-1', TECHNICIAN)
    await openMetersTab()
    fireEvent.change(screen.getByTestId('meters-value'), { target: { value: '130' } })
    // a Cyrillic letter is two bytes: 250 letters are the cap, one more is over it
    fireEvent.change(screen.getByTestId('meters-note'), { target: { value: 'я'.repeat(250) } })
    expect(screen.queryByText('The note is too long. Shorten it.')).not.toBeInTheDocument()
    expect(screen.getByTestId('meters-submit')).toBeEnabled()

    fireEvent.change(screen.getByTestId('meters-note'), { target: { value: 'я'.repeat(251) } })
    expect(await screen.findByText('The note is too long. Shorten it.')).toBeInTheDocument()
    expect(screen.getByTestId('meters-submit')).toBeDisabled()
    expect(screen.queryByTestId('meters-note-counter')).not.toBeInTheDocument()
    expect(screen.getByTestId('meters-panel')).not.toHaveTextContent(/bytes/)
    fireEvent.click(screen.getByTestId('meters-submit'))
    expect(bodiesOf(client, `${API}/meters/m-1/readings`)).toHaveLength(0)
  })

  it('gives every meter its own idempotency key and renews it after a success', async () => {
    serve()
    renderMaintenance('/admin/maintenance/plan/c-1', TECHNICIAN)
    await openMetersTab()
    fireEvent.change(screen.getByTestId('meters-value'), { target: { value: '130' } })
    fireEvent.click(screen.getByTestId('meters-submit'))
    await waitFor(() => expect(bodiesOf(client, `${API}/meters/m-1/readings`)).toHaveLength(1))
    // the same body on another meter of the same card: the key of one meter is not the key of another
    // (the server scopes an idempotency key to the tenant, not to the meter)
    await choose('meters-picker', 'm-2')
    fireEvent.change(screen.getByTestId('meters-value'), { target: { value: '130' } })
    fireEvent.click(screen.getByTestId('meters-submit'))
    await waitFor(() => expect(bodiesOf(client, `${API}/meters/m-2/readings`)).toHaveLength(1))
    const first = bodiesOf(client, `${API}/meters/m-1/readings`)[0]
    const second = bodiesOf(client, `${API}/meters/m-2/readings`)[0]
    expect(first['idempotency_key']).not.toBe(second['idempotency_key'])

    // the entry is done: the next entry of the same meter starts with a new key
    await choose('meters-picker', 'm-1')
    fireEvent.change(screen.getByTestId('meters-value'), { target: { value: '130' } })
    fireEvent.click(screen.getByTestId('meters-submit'))
    await waitFor(() => expect(bodiesOf(client, `${API}/meters/m-1/readings`)).toHaveLength(2))
    const again = bodiesOf(client, `${API}/meters/m-1/readings`)[1]
    expect(again['idempotency_key']).not.toBe(first['idempotency_key'])
  })
})
