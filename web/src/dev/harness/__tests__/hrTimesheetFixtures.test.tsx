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
  it('registers the five screens the screenshot matrix is taken of', () => {
    expect(Object.keys(HARNESS_SCREENS)).toEqual(
      expect.arrayContaining([
        'hr-timesheet',
        'hr-timesheet-cell',
        'hr-timesheet-closed',
        'hr-timesheet-empty',
        'hr-timesheet-print',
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
})
