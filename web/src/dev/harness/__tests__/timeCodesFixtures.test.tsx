// @vitest-environment jsdom
/**
 * T-4402: the harness screens of the Time codes settings screen (row B3 of docs/bp/hr/codes-table.md).
 * `time-codes-shell` is the real shell around the real screen: the entry of the screen is in the
 * navigation of the shell there (the other screens of the file render the page alone, so the menu is
 * not visible in them).
 *
 * REQ-945: the entries of Company administration sit in branches now, and a closed branch draws no
 * links. The branch of the screen is opened before its entry is read.
 */
import { afterEach, describe, expect, it } from 'vitest'
import { cleanup, fireEvent, render, screen } from '@testing-library/react'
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

/** The real shell settles after its memberships read. On a busy machine that takes longer than the default
 *  budget of testing-library (1000 ms) — the file failed in the checks gate of 12 Dec 2026 with an expired
 *  wait, not with a wrong value — so the waits of this file carry the budget the repository uses for a slow
 *  render (see stockNegativeBalance.test.tsx in this folder). The assertions are unchanged. */
const SHELL_WAIT = { timeout: 10_000 }

/** The budget of a test (5000 ms by default in vitest) must outlast the wait above. */
const TEST_TIMEOUT = 20_000

describe('the harness screens of the time codes', () => {
  it('registers the screen of the shell next to the screen alone', () => {
    expect(Object.keys(HARNESS_SCREENS)).toEqual(expect.arrayContaining(['time-codes', 'time-codes-shell']))
  })

  it('the screen of the shell shows the entry of the screen in the navigation of the shell', async () => {
    renderHarness('time-codes-shell')
    // REQ-945: the entry sits in the branch Reference data, so the branch is open first.
    fireEvent.click(await screen.findByRole('button', { name: 'Reference data' }, SHELL_WAIT))
    const entry = await screen.findByRole('link', { name: 'Time codes' }, SHELL_WAIT)
    expect(entry.getAttribute('href')).toBe('/admin/time-codes')
  }, TEST_TIMEOUT)

  it('the screen of the shell shows the table of the kinds of time', async () => {
    renderHarness('time-codes-shell')
    expect(await screen.findByTestId('time-code-kind-worked_day', undefined, SHELL_WAIT)).toBeTruthy()
    expect(await screen.findByTestId('time-code-code-worked_day', undefined, SHELL_WAIT)).toBeTruthy()
  }, TEST_TIMEOUT)

  it('the entry of the screen is in the navigation in Russian too', async () => {
    renderHarness('time-codes-shell', '?lang=ru')
    // REQ-945: the branch of the screen is open first; its name is the word of the group in this language.
    fireEvent.click(await screen.findByRole('button', { name: 'Справочные данные' }, SHELL_WAIT))
    const entry = await screen.findByRole('link', { name: 'Коды времени' }, SHELL_WAIT)
    expect(entry.getAttribute('href')).toBe('/admin/time-codes')
  }, TEST_TIMEOUT)
})
