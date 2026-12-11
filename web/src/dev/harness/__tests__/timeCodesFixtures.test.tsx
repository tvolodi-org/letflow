// @vitest-environment jsdom
/**
 * T-4402: the harness screens of the Time codes settings screen (row B3 of docs/bp/hr/codes-table.md).
 * `time-codes-shell` is the real shell around the real screen: the entry of the screen is in the
 * navigation of the shell there (the other screens of the file render the page alone, so the menu is
 * not visible in them).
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

describe('the harness screens of the time codes', () => {
  it('registers the screen of the shell next to the screen alone', () => {
    expect(Object.keys(HARNESS_SCREENS)).toEqual(expect.arrayContaining(['time-codes', 'time-codes-shell']))
  })

  it('the screen of the shell shows the entry of the screen in the navigation of the shell', async () => {
    renderHarness('time-codes-shell')
    const entry = await screen.findByRole('link', { name: 'Time codes' })
    expect(entry.getAttribute('href')).toBe('/admin/time-codes')
  })

  it('the screen of the shell shows the table of the kinds of time', async () => {
    renderHarness('time-codes-shell')
    expect(await screen.findByTestId('time-code-kind-worked_day')).toBeTruthy()
    expect(await screen.findByTestId('time-code-code-worked_day')).toBeTruthy()
  })

  it('the entry of the screen is in the navigation in Russian too', async () => {
    renderHarness('time-codes-shell', '?lang=ru')
    const entry = await screen.findByRole('link', { name: 'Коды времени' })
    expect(entry.getAttribute('href')).toBe('/admin/time-codes')
  })
})
