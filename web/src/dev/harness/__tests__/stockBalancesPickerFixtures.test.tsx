// @vitest-environment jsdom
/** REQ-968 slice 2: the harness screen of the balances filters renders through the harness: the shared
 *  search-and-choose picker of the balances screen with its list open. */
import { afterEach, describe, expect, it } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, render, screen } from '@testing-library/react'
import { MemoryRouter, Route, Routes } from 'react-router-dom'
import { HarnessPage } from '../HarnessPage'
import { HARNESS_SCREENS } from '../registry'

expect.extend(jestDomMatchers)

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

describe('the harness screens of the balances filters', () => {
  it('registers the screen of the family', () => {
    expect(Object.keys(HARNESS_SCREENS)).toEqual(expect.arrayContaining(['stock-balances-picker']))
  })

  it('the item filter opens its list with the item of the tenant', async () => {
    renderHarness('stock-balances-picker')
    const list = await screen.findByTestId('balance-filter-item-list')
    // the item is shown CODE - Title (rule 17: the item codes are what people type)
    expect(list.textContent).toContain('ITM-0001')
    expect(list.textContent).toContain('Safety helmet')
    expect((list.textContent ?? '').indexOf('ITM-0001')).toBeLessThan((list.textContent ?? '').indexOf('Safety helmet'))
  })

  it('registers the screen of the phone sheet (the browser test drives it with the mouse)', () => {
    expect(Object.keys(HARNESS_SCREENS)).toEqual(expect.arrayContaining(['stock-balances-picker-phone']))
  })

  it('the screen of the phone sheet opens nothing by itself (the test presses the controls)', async () => {
    renderHarness('stock-balances-picker-phone')
    // The screen is there; the sheet of the filters is NOT open: the test opens it with the mouse.
    await screen.findByTestId('balance-filter-item-input')
    expect(screen.queryByTestId('filter-bar-sheet')).toBeNull()
  })
})
