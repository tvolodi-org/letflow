// @vitest-environment jsdom
/**
 * T-4414: the harness screens of the month timesheet (HR slice H6, row H6-4; BP-PLATFORM-60).
 *
 * The screenshot matrix of this task is taken of these five screens, so this file proves that each of
 * them renders the state its capture shows: the grid of an open month, the dialog of a cell, the closed
 * month and the empty month, and the open print menu. The data of the fixture is invented (D-261).
 */
import { afterEach, describe, expect, it } from 'vitest'
import { cleanup, render, screen } from '@testing-library/react'
import { MemoryRouter, Route, Routes } from 'react-router-dom'
import { HarnessPage } from '../HarnessPage'
import { HARNESS_SCREENS } from '../registry'

function renderHarness(screenName: string, query = '') {
  return render(
    <MemoryRouter initialEntries={[`/__harness/${screenName}${query}`]}>
      <Routes>
        <Route path="/__harness/:screen/*" element={<HarnessPage />} />
      </Routes>
    </MemoryRouter>,
  )
}

afterEach(() => {
  cleanup()
  document.documentElement.removeAttribute('data-theme')
  document.documentElement.removeAttribute('lang')
})

/** The screen of the cell drives itself (it clicks the cell), so its wait is longer than the default. */
const WAIT = { timeout: 10_000 }

/** The budget of a test (5000 ms by default in vitest) must outlast the wait above. */
const TEST_TIMEOUT = 20_000

describe('the harness screens of the month timesheet', () => {
  it('registers the ten screens the screenshot matrix is taken of', () => {
    expect(Object.keys(HARNESS_SCREENS)).toEqual(
      expect.arrayContaining([
        'hr-timesheet',
        'hr-timesheet-cell',
        'hr-timesheet-closed',
        'hr-timesheet-empty',
        'hr-timesheet-print',
        'hr-timesheet-close',
        'hr-timesheet-reopen',
        'hr-timesheet-history',
        'hr-timesheet-warnings',
        'hr-timesheet-print-error',
      ]),
    )
  })

  it('the sheet shows the rows of the month, the norm and the legend', async () => {
    renderHarness('hr-timesheet')
    expect(await screen.findByText('Invented Person One', undefined, WAIT)).toBeTruthy()
    expect(screen.getByTestId('hr-timesheet-norm').textContent).toContain('20 working days, 160 hours')
    expect(screen.getByTestId('hr-timesheet-legend').textContent).toContain('The codes of this month')
  }, TEST_TIMEOUT)

  it('the sheet of the cell opens the dialog of the cell', async () => {
    renderHarness('hr-timesheet-cell')
    expect(await screen.findByTestId('hr-timesheet-cell-dialog', undefined, WAIT)).toBeTruthy()
    // the cell of the fixture carries a correction, so the dialog offers the "back to computed" action
    expect(await screen.findByTestId('hr-timesheet-uncorrect', undefined, WAIT)).toBeTruthy()
  }, TEST_TIMEOUT)

  it('the print screen opens the print menu with the filled sheet and the empty form', async () => {
    renderHarness('hr-timesheet-print')
    expect(await screen.findByTestId('hr-timesheet-print-empty-pdf-ru', undefined, WAIT)).toBeTruthy()
    expect(screen.getByTestId('hr-timesheet-print-filled-docx-kk')).toBeTruthy()
  }, TEST_TIMEOUT)

  it('the closed month says that it is closed and offers the reopening', async () => {
    renderHarness('hr-timesheet-closed')
    expect(
      await screen.findByText('The month is closed. Reopen it with a reason to change anything.', undefined, WAIT),
    ).toBeTruthy()
    expect(screen.getByTestId('hr-timesheet-reopen')).toBeTruthy()
  }, TEST_TIMEOUT)

  it('the empty month says that nobody works in it', async () => {
    renderHarness('hr-timesheet-empty')
    expect(await screen.findByText('Nobody works in this month', undefined, WAIT)).toBeTruthy()
  }, TEST_TIMEOUT)

  it('the sheet of the month is in Russian too', async () => {
    renderHarness('hr-timesheet', '?lang=ru')
    expect(await screen.findByText('Табель', undefined, WAIT)).toBeTruthy()
  }, TEST_TIMEOUT)

  it('the close screen opens the confirmation of the close with the warning of the conflicts', async () => {
    renderHarness('hr-timesheet-close')
    const dialog = await screen.findByTestId('hr-timesheet-close-dialog', undefined, WAIT)
    expect(dialog.textContent).toContain('Close the month?')
    // the month holds a cell with two kinds of time, so the dialog warns about it before it is closed
    expect(dialog.textContent).toContain('cells hold two kinds of time at once')
    // the conflicting cell of the grid behind the dialog names the conflict with a word
    const cell = screen.getByTestId('hr-timesheet-cell-0-5')
    expect(cell.querySelector('.sr-only')?.textContent).toBe('Conflict')
  }, TEST_TIMEOUT)

  it('the reopen screen opens the dialog of the reopening and names the missing reason', async () => {
    renderHarness('hr-timesheet-reopen')
    expect(await screen.findByTestId('hr-timesheet-reopen-dialog', undefined, WAIT)).toBeTruthy()
    // the reason is required: the dialog says so under the field and asks for nothing of the server
    expect(await screen.findByText('Write a reason.', undefined, WAIT)).toBeTruthy()
  }, TEST_TIMEOUT)

  it('the history screen shows the close and the reopen with its reason', async () => {
    renderHarness('hr-timesheet-history')
    const lines = await screen.findAllByTestId('hr-timesheet-history-line', undefined, WAIT)
    expect(lines.length).toBe(4)
    expect(lines[0].textContent).toContain('The month was closed.')
    expect(lines[1].textContent).toContain('The month was reopened.')
    expect(lines[1].textContent).toContain('A wrong day')
    expect(lines[2].textContent).toContain('Worked day, 6 h → Sick leave')
    expect(lines[3].textContent).toContain('Sick leave → computed value')
  }, TEST_TIMEOUT)

  it('the warnings screen shows the three warnings of the month', async () => {
    renderHarness('hr-timesheet-warnings')
    await screen.findByText('Invented Person One', undefined, WAIT)
    const banners = screen.getAllByTestId('banner')
    expect(banners.length).toBe(3)
    expect(banners.every((b) => b.getAttribute('data-tone') === 'warning')).toBe(true)
    expect(banners[0].textContent).toContain('cells hold two kinds of time at once')
    expect(banners[1].textContent).toContain('These kinds have no code in the codes table')
    expect(banners[2].textContent).toContain('does not cover this year')
  }, TEST_TIMEOUT)

  it('the print error screen shows the refusal of the print', async () => {
    renderHarness('hr-timesheet-print-error')
    expect(await screen.findByTestId('hr-timesheet-print-error', undefined, WAIT)).toBeTruthy()
    expect(screen.getByText('The form could not be prepared.')).toBeTruthy()
  }, TEST_TIMEOUT)
})
