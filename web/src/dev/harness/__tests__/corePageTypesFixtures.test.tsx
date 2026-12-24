// @vitest-environment jsdom
/** T-5101: the harness screens of the core pages of `web/src/pages` that had no screen of their own.
 *
 *  A capture of a changed surface has to SHOW that surface, so the three screens of this file render the
 *  REAL pages: the page a "start a process" menu entry opens, the poll of the tenant onboarding and the
 *  outcome of a registration. The test renders each of them and reads the marker of the page itself, so a
 *  fixture that silently stopped rendering the page (a broken route pattern, a missing permission) is red
 *  here rather than in a capture nobody reads. */
import { afterEach, describe, expect, it } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, render, screen } from '@testing-library/react'
import { MemoryRouter, Route, Routes } from 'react-router-dom'
import { HarnessPage } from '../HarnessPage'
import { HARNESS_SCREENS } from '../registry'

expect.extend(jestDomMatchers)

function renderHarness(screenName: string) {
  return render(
    <MemoryRouter initialEntries={[`/__harness/${screenName}`]}>
      <Routes>
        <Route path="/__harness/:screen/*" element={<HarnessPage />} />
      </Routes>
    </MemoryRouter>,
  )
}

afterEach(() => cleanup())

/** The budget of a test (5000 ms by default in vitest) must outlast the renders of these pages. */
const TEST_TIMEOUT = 20_000

describe('the harness screens of the core pages', () => {
  it('registers the screens', () => {
    expect(Object.keys(HARNESS_SCREENS)).toEqual(
      expect.arrayContaining(['start-entry-page', 'onboarding-progress-page', 'onboarding-result-page']),
    )
  })

  it('the start entry shows the process of the entry and its Start button', async () => {
    renderHarness('start-entry-page')
    expect(await screen.findByTestId('start-entry-page', {}, { timeout: 10_000 })).toBeInTheDocument()
    expect(await screen.findByTestId('start-entry-button', {}, { timeout: 10_000 })).toBeInTheDocument()
  }, TEST_TIMEOUT)

  it('the onboarding progress shows the poll of the registration', async () => {
    renderHarness('onboarding-progress-page')
    expect(await screen.findByRole('status', { name: 'Onboarding in progress' }, { timeout: 10_000 })).toBeInTheDocument()
  }, TEST_TIMEOUT)

  it('the onboarding result shows the record of the registration', async () => {
    renderHarness('onboarding-result-page')
    expect(
      await screen.findByText(/Tenant created, but not yet loginable/, {}, { timeout: 10_000 }),
    ).toBeInTheDocument()
    expect(await screen.findByText('known-co', {}, { timeout: 10_000 })).toBeInTheDocument()
  }, TEST_TIMEOUT)
})
