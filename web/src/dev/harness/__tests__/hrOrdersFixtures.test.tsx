// @vitest-environment jsdom
/**
 * T-4429: the harness screens of the order screens (row W1 of docs/bp/hr/h2-order-engine.md).
 * `hr-order-cancelling` is the approved order with the cancelling section open: a shot cannot
 * click, so the fixture clicks "Cancel by order" itself (the harness helper of the card screens).
 */
import { afterEach, describe, expect, it } from 'vitest'
import { cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react'
import { MemoryRouter, Route, Routes } from 'react-router-dom'
import { HarnessPage } from '../HarnessPage'
import { HARNESS_SCREENS } from '../registry'

function renderHarness(screenName: string, query = '') {
  return render(
    <MemoryRouter initialEntries={[`/__harness/${screenName}${query}`]}>
      <Routes>
        <Route path="/__harness/:screen/*" element={<HarnessPage />} />
      </Routes>
    </MemoryRouter>,
  )
}

/** The fields of the cancelling section carry their id, not a test id. */
const cancelReason = () => document.getElementById('hr-order-cancel-reason')
const cancelBasis = () => document.getElementById('hr-order-cancel-basis')
/** The field of the basis of the order carries its id too. */
const basisField = () => document.getElementById('hr-order-basis') as HTMLInputElement | null

/**
 * The form of an order is filled by an effect that runs AFTER the render in which the order
 * arrives, but the button that saves it is already in that render. The harness presses that
 * button itself (the fixture's ClickTestIds) as soon as it exists, so under load the press lands
 * in the window between the two: the screen refuses the empty basis under its field, sends
 * nothing, and the banner of the server never comes (T-5008).
 *
 * A test that needs the answer of the server waits for the filled form and presses the save
 * itself. The press of the harness is harmless: the button is disabled while the save is in
 * flight, and the second press only repeats the same refusal.
 */
async function pressTheSaveOfAFilledOrder() {
  await waitFor(() => expect(basisField()?.value).toBeTruthy(), { timeout: 15000 })
  fireEvent.click(await screen.findByTestId('hr-order-save'))
}

afterEach(() => {
  cleanup()
  document.documentElement.removeAttribute('data-theme')
  document.documentElement.removeAttribute('lang')
})

describe('the harness screens of the orders', () => {
  it('registers the screens of the register, of the draft and of the cancelling order', () => {
    expect(Object.keys(HARNESS_SCREENS)).toEqual(
      expect.arrayContaining(['hr-orders', 'hr-orders-empty', 'hr-order-draft', 'hr-order-cancelling']),
    )
  })

  it('the screen of the cancelling order opens the reason and the basis of the cancellation', async () => {
    renderHarness('hr-order-cancelling')
    await waitFor(() => expect(cancelReason()).toBeTruthy())
    expect(cancelBasis()).toBeTruthy()
  })

  it('the screen of the approved order keeps the cancelling section closed', async () => {
    renderHarness('hr-order-approved')
    expect(await screen.findByTestId('hr-order-cancel')).toBeTruthy()
    expect(cancelReason()).toBeNull()
  })

  it('registers the states the user meets on the way to the orders', () => {
    expect(Object.keys(HARNESS_SCREENS)).toEqual(
      expect.arrayContaining([
        'hr-orders-loading',
        'hr-orders-error',
        'hr-orders-denied',
        'hr-order-denied',
        'hr-order-refusal',
      ]),
    )
  })

  it('the register says that it shows only the first rows when the server read more than the screen shows', async () => {
    renderHarness('hr-orders-truncated')
    const notice = await screen.findByTestId('list-truncated')
    expect(notice.textContent).toContain('Only the first 500 orders are shown.')
  })

  it('the register shows the banner of the load error with its retry', async () => {
    renderHarness('hr-orders-error')
    expect(await screen.findByText('The order register could not be loaded.')).toBeTruthy()
    expect(screen.getByText('Try again')).toBeTruthy()
  })

  it('the register shows the missing permission when the server refuses the list', async () => {
    renderHarness('hr-orders-denied')
    expect(await screen.findByTestId('permission-denied')).toBeTruthy()
  })

  it('the order shows the missing permission when the server refuses the order', async () => {
    renderHarness('hr-order-denied')
    expect(await screen.findByTestId('permission-denied')).toBeTruthy()
  })

  it('the order refuses the save without a basis under the field', async () => {
    renderHarness('hr-order-refusal')
    await waitFor(() => expect(document.querySelector('.lf-error')?.textContent).toBe('Write the basis of the order.'))
  })
})

/** The states of the transfer order (the gap analysis P-10, BP-HR-81): the screens the shots of the
 *  state table show. */
describe('the harness screens of the transfer order', () => {
  it('registers the screens of the kind', () => {
    expect(Object.keys(HARNESS_SCREENS)).toEqual(
      expect.arrayContaining([
        'hr-order-transfer',
        'hr-order-transfer-draft',
        'hr-order-transfer-refusal',
        'hr-order-transfer-no-date',
        'hr-order-transfer-print-menu',
        'hr-order-transfer-units-unavailable',
      ]),
    )
  })

  it('the pickers of the transfer show the load error with its retry when the org structure cannot be read', async () => {
    renderHarness('hr-order-transfer-units-unavailable')
    const banner = await screen.findByText('The units of the company could not be read.')
    expect(banner.closest('[role="alert"]')).toBeTruthy()
    // the banner of the units and the banner of the positions, each with its own retry
    expect(screen.getAllByRole('button', { name: 'Retry' }).length).toBe(2)
  })

  it(
    'the refusal of the server is a banner with the sentence of the check of the placement',
    { timeout: 20000 },
    async () => {
      renderHarness('hr-order-transfer-refusal')
      await pressTheSaveOfAFilledOrder()
      expect(
        await screen.findByText(
          'The transfer changes nothing: the employee is already in that unit and in that position.',
          {},
          { timeout: 15000 },
        ),
      ).toBeTruthy()
      // The cause is the refusal of the server: the screen refused nothing itself under a field.
      expect(document.querySelector('.lf-error')).toBeNull()
    },
  )

  it(
    'the empty date the move begins is named under its field',
    { timeout: 20000 },
    async () => {
      renderHarness('hr-order-transfer-no-date')
      // The same press as above: the press of the harness can land before the form is filled, and
      // then the screen names the empty basis under its field instead of the empty date.
      await pressTheSaveOfAFilledOrder()
      await waitFor(
        () =>
          expect(document.querySelector('.lf-error')?.textContent).toBe('Write the date the move begins.'),
        { timeout: 15000 },
      )
    },
  )

  it('the print menu of the approved transfer opens the choices of the format and the language', async () => {
    renderHarness('hr-order-transfer-print-menu')
    expect(await screen.findByTestId('hr-order-print-pdf-ru')).toBeTruthy()
    expect(screen.getByTestId('hr-order-print-docx-kk')).toBeTruthy()
  })

  it('the menu of the new orders offers the transfer', async () => {
    renderHarness('hr-orders-new-menu')
    expect(await screen.findByText('Transfer')).toBeTruthy()
  })

  it('the menu of the empty forms offers the form of the transfer', async () => {
    renderHarness('hr-orders-print-empty')
    expect(await screen.findByTestId('hr-orders-print-empty-transfer-pdf-ru')).toBeTruthy()
  })
})
