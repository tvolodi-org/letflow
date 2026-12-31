// @vitest-environment jsdom
/** REQ-968 slice 3: the harness screens of the quick count pickers (fixtures/quickCountScreens.tsx) render
 *  through the harness: the place list open, and the required place and department marked empty. */
import { afterEach, describe, expect, it } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, render, screen, waitFor } from '@testing-library/react'
import { MemoryRouter, Route, Routes } from 'react-router-dom'
import { HarnessPage } from '../HarnessPage'
import { quickCountScreens } from '../fixtures/quickCountScreens'

expect.extend(jestDomMatchers)

const PLACE = 'stock-quick-count-picker-place'
const REQUIRED = 'stock-quick-count-picker-required'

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

describe('the harness screens of the quick count pickers', () => {
  it('are part of the quick count family', () => {
    expect(quickCountScreens.map((s) => s.name)).toEqual(expect.arrayContaining([PLACE, REQUIRED]))
  })

  it('opens the place list by itself, with the parents of a place on its second line', async () => {
    renderHarness(PLACE)
    const child = await screen.findByTestId('qc-field-location-option-l2', undefined, { timeout: 4000 })
    expect(child.querySelector('.lf-ref')?.textContent).toContain('Receiving dock')
    expect(child.querySelector('.lf-refpicker__parents')?.textContent).toBe('Warehouse A')
  })

  it('marks the empty place and department, each on its own field', async () => {
    renderHarness(REQUIRED)
    await screen.findByTestId('quick-count-form')
    for (const name of ['location', 'org-unit']) {
      await waitFor(() => expect(screen.getByTestId(`qc-field-${name}-input`)).toHaveAttribute('aria-invalid', 'true'))
    }
  })
})
