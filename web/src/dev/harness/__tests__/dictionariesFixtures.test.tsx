// @vitest-environment jsdom
/** T-4774: the harness screens of the Dictionaries settings screen and the DictionaryPicker render their states. */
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

describe('the harness screens of the dictionaries', () => {
  it('registers the screens', () => {
    expect(Object.keys(HARNESS_SCREENS)).toEqual(
      expect.arrayContaining(['dictionaries', 'dictionaries-empty', 'dictionaries-list', 'dictionaries-nav', 'dictionary-picker', 'dictionary-picker-open', 'dictionary-picker-chosen', 'dictionary-picker-hidden', 'dictionary-picker-unmatched']),
    )
  })

  it('the screen shows the system and the tenant values', async () => {
    renderHarness('dictionaries')
    expect(await screen.findByTestId('dict-name-ATL')).toHaveTextContent('Atlantis')
    expect(screen.getByTestId('dict-system-note-KZ')).toBeInTheDocument()
    expect(screen.getByTestId('dict-status-OLD')).toHaveTextContent('Hidden')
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
    expect(await screen.findByRole('link', { name: 'Dictionaries' })).toBeInTheDocument()
  })
})
