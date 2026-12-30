// @vitest-environment jsdom
/** REQ-969: the harness screens of the locations family render through the harness: the parent picker
 *  with its list open, the move dialog and the list of the new parent above it. */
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

describe('the harness screens of the locations family', () => {
  it('registers the screens of the family', () => {
    expect(Object.keys(HARNESS_SCREENS)).toEqual(
      expect.arrayContaining([
        'locations',
        'locations-create',
        'locations-picker-open',
        'locations-picker-nomatch',
        'locations-move',
        'locations-move-picker',
        'location-links',
        'location-links-picker',
      ]),
    )
  })

  it('the parent picker of the create form opens its list with the places of the tree', async () => {
    renderHarness('locations-picker-open')
    const list = await screen.findByTestId('loc-field-parent_id-list')
    expect(list.textContent).toContain('Zone A: fast moving goods and consumables')
    // the parents of a place stand on the second line of its row
    expect(screen.getByTestId('loc-field-parent_id-option-n-a1').textContent).toContain(
      'Almaty central warehouse / Zone A: fast moving goods and consumables',
    )
  })

  it('a term that matches nothing shows the state of the picker', async () => {
    renderHarness('locations-picker-nomatch')
    expect(await screen.findByTestId('loc-field-parent_id-no-match')).toBeTruthy()
  })

  it('the move dialog opens and the list of the new parent stands above it', async () => {
    renderHarness('locations-move-picker')
    expect(await screen.findByTestId('loc-move')).toBeTruthy()
    const list = await screen.findByTestId('loc-field-move_to-list')
    expect(list.textContent).toContain('Almaty central warehouse')
  })

  it('the end of a link opens its list with the places that are not linked yet', async () => {
    renderHarness('location-links-picker')
    const list = await screen.findByTestId('loc-field-add-list')
    expect(list.textContent).toContain('Astana depot')
    // the places that are linked already are not offered
    expect(list.textContent).not.toContain('Receiving dock')
  })
})
