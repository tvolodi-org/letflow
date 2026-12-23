// @vitest-environment jsdom
/** T-5100: the harness screens of the page type mount the REAL AppShell, so the content column of the shell
 *  is the one the capture shows. The declaration of a page reaches the shell through the context, and the
 *  shell draws the column of the declared type. */
import { afterEach, describe, expect, it } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, render, screen, waitFor } from '@testing-library/react'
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

/** The real shell settles after its own reads. On a busy machine that takes longer than the default budget of
 *  testing-library, so the wait of this file carries the budget the repository uses for a slow render. */
const SHELL_WAIT = { timeout: 10_000 }

/** The budget of a test (5000 ms by default in vitest) must outlast the wait above. */
const TEST_TIMEOUT = 20_000

/** The content column of the shell: the class it draws is the width of the page. */
function columnClass(): string | undefined {
  return document.querySelector('main#main-content')?.className
}

describe('the harness screens of the page type', () => {
  it('registers the screens', () => {
    expect(Object.keys(HARNESS_SCREENS)).toEqual(
      expect.arrayContaining(['page-type-data', 'page-type-form', 'page-type-reading']),
    )
  })

  it('a data page fills the window', async () => {
    renderHarness('page-type-data')
    expect(await screen.findByTestId('page-header', {}, SHELL_WAIT)).toBeInTheDocument()
    await waitFor(() => expect(columnClass()).toContain('lf-content--fluid'), SHELL_WAIT)
  }, TEST_TIMEOUT)

  it('a form page keeps the capped column', async () => {
    renderHarness('page-type-form')
    expect(await screen.findByTestId('page-header', {}, SHELL_WAIT)).toBeInTheDocument()
    await waitFor(() => expect(columnClass()).toBe('lf-content'), SHELL_WAIT)
  }, TEST_TIMEOUT)

  it('a reading page gets the measure column', async () => {
    renderHarness('page-type-reading')
    expect(await screen.findByTestId('page-header', {}, SHELL_WAIT)).toBeInTheDocument()
    await waitFor(() => expect(columnClass()).toBe('lf-content lf-content--reading'), SHELL_WAIT)
  }, TEST_TIMEOUT)
})
