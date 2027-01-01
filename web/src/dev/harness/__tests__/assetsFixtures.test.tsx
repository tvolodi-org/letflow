// @vitest-environment jsdom
/** T-5560 (REQ-755 AC6): the retire dialog of the asset card has a harness screen of its own, so the
 *  screenshot matrix of the design-system skill can show it. The screen is
 *  `asset-cards-retire` of web/src/dev/harness/fixtures/assets.tsx (the fixture file of the asset card
 *  screens); it presses the Retire button of the card panel of
 *  web/src/modules/assets/AssetCardsPage.tsx, because a shot cannot click.
 */
import { afterEach, describe, expect, it } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, render, screen } from '@testing-library/react'
import { MemoryRouter, Route, Routes } from 'react-router-dom'
import { HarnessPage } from '../HarnessPage'
import { assetsScreens } from '../fixtures/assets'
import { assetsMessages } from '@/modules/assets/assetsMessages'

expect.extend(jestDomMatchers)

const en = assetsMessages.en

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

describe('the harness screen of the retire dialog of the asset card', () => {
  it('is registered with the screens of the asset cards', () => {
    expect(assetsScreens.map((s) => s.name)).toEqual(expect.arrayContaining(['asset-cards-retire']))
  })

  it('opens the retire dialog of the card panel on its own', async () => {
    renderHarness('asset-cards-retire')
    // the button of the panel carries the hook the harness presses
    expect(await screen.findByTestId('card-retire', undefined, { timeout: 4000 })).toBeInTheDocument()
    const dialog = await screen.findByRole('dialog', undefined, { timeout: 4000 })
    expect(dialog).toHaveTextContent(en['assets.retire.title']!)
    // the dialog names the card that is retired
    expect(dialog).toHaveTextContent('Delivery van Gazelle Next')
  })
})
