// @vitest-environment jsdom
/** T-4774: the harness screens of the Dictionaries settings screen and the DictionaryPicker render their states. */
import { afterEach, describe, expect, it } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, render, screen, within } from '@testing-library/react'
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

/** The real shell settles after its memberships read. On a busy machine that takes longer than the default
 *  budget of testing-library (1000 ms) — the file failed in the checks gate of 22 Dec 2026 with an expired
 *  wait, not with a wrong value — so the wait of this file carries the budget the repository uses for a slow
 *  render (see timeCodesFixtures.test.tsx in this folder). The assertions are unchanged. */
const SHELL_WAIT = { timeout: 10_000 }

/** The budget of a test (5000 ms by default in vitest) must outlast the wait above. */
const TEST_TIMEOUT = 20_000

describe('the harness screens of the dictionaries', () => {
  it('registers the screens', () => {
    expect(Object.keys(HARNESS_SCREENS)).toEqual(
      expect.arrayContaining(['dictionaries', 'dictionaries-empty', 'dictionaries-list', 'dictionaries-nav', 'dictionaries-rename', 'dictionary-picker', 'dictionary-picker-open', 'dictionary-picker-chosen', 'dictionary-picker-hidden', 'dictionary-picker-unmatched', 'dictionary-picker-nothing']),
    )
  })

  it('the screen shows the system and the tenant values', async () => {
    renderHarness('dictionaries')
    expect(await screen.findByTestId('dict-name-ATL')).toHaveTextContent('Atlantis')
    expect(screen.getByTestId('dict-system-note-KZ')).toBeInTheDocument()
    expect(screen.getByTestId('dict-status-OLD')).toHaveTextContent('Hidden')
  })

  it('the screen shows the "Used by" panel: the module fields, and "not used" when none', async () => {
    renderHarness('dictionaries')
    const panel = await screen.findByTestId('dictionary-used-by')
    expect(await within(panel).findByText('citizenship')).toBeInTheDocument()
    cleanup()
    renderHarness('dictionaries-empty')
    expect(await screen.findByTestId('dictionary-used-by-none')).toHaveTextContent('Not used by any module yet.')
  })

  it('the rename screen opens the rename row of a tenant value with its labels', async () => {
    renderHarness('dictionaries-rename')
    expect(await screen.findByTestId('dict-rename-en-ATL')).toHaveValue('Atlantis')
    // The add form below carries the same labels, so the row of the table is the scope of the search.
    const row = within(screen.getByTestId('dict-rename-ATL'))
    for (const label of ['Name in Kazakh', 'Name in Russian', 'Name in English']) {
      expect(row.getByText(label).className).not.toContain('sr-only')
    }
  })

  it('the picker screen shows the empty result of a search that matches nothing', async () => {
    renderHarness('dictionary-picker-nothing')
    expect(await screen.findByTestId('dictionary-picker-empty')).toHaveTextContent('Nothing found for this search.')
  })

  it('the open picker lists the active values only', async () => {
    renderHarness('dictionary-picker-open')
    expect(await screen.findByTestId('dictionary-picker-option-KZ')).toBeInTheDocument()
    expect(screen.queryByTestId('dictionary-picker-option-OLD')).toBeNull()
  })

  it('the picker keeps a hidden value and shows an unmatched text', async () => {
    renderHarness('dictionary-picker-hidden')
    const input = await screen.findByTestId('dictionary-picker-input')
    await screen.findByDisplayValue('OLD – Old territory (hidden)')
    expect(input).toBeInTheDocument()
    cleanup()
    renderHarness('dictionary-picker-unmatched')
    expect(await screen.findByDisplayValue('unmatched: Kazakhstan (free text)')).toBeInTheDocument()
  })

  it('the screen without a forced selection keeps the list first on a narrow host', async () => {
    renderHarness('dictionaries-list')
    expect(await screen.findByTestId('dictionary-row-countries')).toBeInTheDocument()
    expect(screen.queryByTestId('dictionary-values')).toBeNull()
  })

  it('the screen in the real shell shows the menu entry of the nav', async () => {
    renderHarness('dictionaries-nav')
    expect(await screen.findByRole('link', { name: 'Dictionaries' }, SHELL_WAIT)).toBeInTheDocument()
  }, TEST_TIMEOUT)
})
