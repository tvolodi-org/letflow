// @vitest-environment jsdom
/** REQ-822 (K7b): the harness screens of the add of a found item show the two refusals the server can
 *  answer: no answer at all (the item may have been added, so the person checks the lines) and a card that
 *  cannot be read any more (the count stands, the card is the problem). */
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

afterEach(() => {
  cleanup()
  document.documentElement.removeAttribute('data-theme')
  document.documentElement.removeAttribute('lang')
})

describe('the harness screens of the found item of the count sheet', () => {
  it('registers the screens of the two refusals of the add', () => {
    expect(Object.keys(HARNESS_SCREENS)).toEqual(
      expect.arrayContaining(['assets-sheet-found-noanswer', 'assets-sheet-found-cardgone']),
    )
  })

  it('the add with no answer says that there was no answer', async () => {
    renderHarness('assets-sheet-found-noanswer')
    expect(
      await screen.findByText('No answer. Check the lines before you add it again.', {}, { timeout: 5000 }),
    ).toBeInTheDocument()
  })

  it('the add of a card that is gone says that the card cannot be read', async () => {
    renderHarness('assets-sheet-found-cardgone')
    expect(await screen.findByText('The asset card cannot be read.', {}, { timeout: 5000 })).toBeInTheDocument()
  })
})
