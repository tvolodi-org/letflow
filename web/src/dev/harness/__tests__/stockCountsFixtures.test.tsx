// @vitest-environment jsdom
/** REQ-968: the harness screens of the count family render through the harness: the pickers of the
 *  count order form, of the surplus form and of the scanner with their list open. */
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

describe('the harness screens of the count family', () => {
  it('registers the screens of the family', () => {
    expect(Object.keys(HARNESS_SCREENS)).toEqual(
      expect.arrayContaining([
        'stock-count-order-form-picker',
        'stock-count-sheet-picker',
        'stock-count-scan-field-picker',
      ]),
    )
  })

  it('the department picker of the count order opens its list with the departments of the tenant', async () => {
    renderHarness('stock-count-order-form-picker')
    const list = await screen.findByTestId('count-field-org-unit-list')
    // the department is shown CODE - Title (rule 17: the org unit codes are what people type)
    expect(list.textContent).toContain('WH-01')
    expect(list.textContent).toContain('Central warehouse')
  })

  it('the place picker of the surplus form opens its list, a place of the tree with its parents', async () => {
    renderHarness('stock-count-sheet-picker')
    const list = await screen.findByTestId('count-field-place-list')
    expect(list.textContent).toContain('Hall A, shelf 1')
    expect(screen.getByTestId('count-field-place-option-l2').textContent).toContain('Receiving dock')
  })

  it('the current place of the scanner opens its list', async () => {
    renderHarness('stock-count-scan-field-picker')
    const list = await screen.findByTestId('count-field-current-place-list')
    expect(list.textContent).toContain('Hall A, shelf 1')
  })
})
