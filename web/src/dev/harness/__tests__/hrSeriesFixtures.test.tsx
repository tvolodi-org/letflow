// @vitest-environment jsdom
/**
 * T-4430: the harness screens of the order numbering (row W2 of docs/bp/hr/h2-order-engine.md).
 * Every state the officer meets on the way there is a screen of the fixture, and a shot cannot
 * click or type: the screen of the refusal drives the dialog itself (the number below one issued
 * and the reason), so the shot shows the refusal of the server and not an empty dialog.
 */
import { afterEach, describe, expect, it } from 'vitest'
import { cleanup, render, screen, waitFor } from '@testing-library/react'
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

describe('the harness screens of the order numbering', () => {
  it('registers the state of every step the officer meets', () => {
    expect(Object.keys(HARNESS_SCREENS)).toEqual(
      expect.arrayContaining([
        'hr-series',
        'hr-series-empty',
        'hr-series-set',
        'hr-series-refusal',
        'hr-series-loading',
        'hr-series-error',
        'hr-series-denied',
        'hr-series-not-installed',
      ]),
    )
  })

  it('the screen shows the three series with their last used number, the next one and the gap log', async () => {
    renderHarness('hr-series')
    // the letters of the three series (the gap log carries the letters of its own line too)
    await waitFor(() => expect(screen.getAllByTestId('datatable-cell-letters')).toHaveLength(3))
    const letters = screen.getAllByTestId('datatable-cell-letters').map((cell) => cell.textContent)
    expect(letters.slice(0, 3)).toEqual(['Л/С', 'К', 'П'])
    // the last used number of the Л/С series and the number that follows it
    expect(screen.getByText('21')).toBeTruthy()
    expect(screen.getByText('22')).toBeTruthy()
    // the gap log of the series
    expect(screen.getByText('HR-03-К')).toBeTruthy()
    expect(screen.getByText('Stays used (a gap)')).toBeTruthy()
  })

  it('the dialog of the change holds the number the company already used', async () => {
    renderHarness('hr-series-set')
    const number = await screen.findByTestId('hr-series-number')
    await waitFor(() => expect((number as HTMLInputElement).value).toBe('21'))
    expect(screen.getByTestId('hr-series-reason')).toBeTruthy()
  })

  it('the refusal of the server is next to the number field of the dialog', async () => {
    renderHarness('hr-series-refusal')
    const message = await screen.findByText(/That number is below a number already issued\./)
    expect(screen.queryByTestId('hr-series-set-dialog-error')).toBeNull()
    expect(message.closest('.lf-field')?.querySelector('#hr-series-number')).not.toBeNull()
  })

  it('the empty screen says that the company has no series', async () => {
    renderHarness('hr-series-empty')
    const empty = await screen.findAllByTestId('datatable-empty-state')
    expect(empty.length).toBeGreaterThan(0)
    expect(empty[0].textContent).toContain('No series yet')
  })

  it('the loading screen shows the skeleton of the page', async () => {
    renderHarness('hr-series-loading')
    expect((await screen.findAllByTestId('skeleton')).length).toBeGreaterThan(0)
  })

  it('the error screen shows the banner with its retry', async () => {
    renderHarness('hr-series-error')
    expect(await screen.findByText('The numbering could not be loaded.')).toBeTruthy()
    expect(screen.getByText('Try again')).toBeTruthy()
  })

  it('the denied screen shows the missing permission', async () => {
    renderHarness('hr-series-denied')
    expect(await screen.findByTestId('permission-denied')).toBeTruthy()
  })

  it('the screen of a company without the module says so', async () => {
    renderHarness('hr-series-not-installed')
    expect(await screen.findByText('The HR module is not installed in this company.')).toBeTruthy()
  })
})
