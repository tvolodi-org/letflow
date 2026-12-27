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

afterEach(() => {
  cleanup()
  document.documentElement.removeAttribute('data-theme')
  document.documentElement.removeAttribute('lang')
})

/** The screens of the orders drive themselves (the fixture clicks the Save), so their wait is longer than the default.
 *  The wait is the one of the AppShell screens (30 s): the machine is shared and a render of a whole screen can
 *  take seconds when the load is high, which is what the checks step met. */
const WAIT = { timeout: 30_000 }

/** The budget of a test (5000 ms by default in vitest) must outlast the wait above. */
const TEST_TIMEOUT = 60_000

/** The field of the basis of the order carries its id too. */
const basisField = () => document.getElementById('hr-order-basis') as HTMLInputElement | null

/**
 * The form of an order is filled by an effect that runs AFTER the render in which the order
 * arrives, but the button that saves it is already in that render. The harness presses that
 * button itself (the fixture's ClickTestIds); the fixture waits a few polls for the button to
 * settle, which is a guess about the timing, and under load the press can still land in the
 * window between the two: the screen refuses the empty basis under its field, sends nothing, and
 * the banner of the server never comes (T-5008).
 *
 * A test that needs the answer of the server waits for the filled form — the condition itself,
 * not a guess about its timing — and presses the save itself. The press of the harness is
 * harmless: the button is disabled while the save is in flight, and the second press only
 * repeats the same refusal.
 */
async function pressTheSaveOfAFilledOrder() {
  await waitFor(() => expect(basisField()?.value).toBeTruthy(), WAIT)
  fireEvent.click(await screen.findByTestId('hr-order-save', undefined, WAIT))
}

describe('the harness screens of the orders', () => {
  it('registers the screens of the register, of the draft and of the cancelling order', () => {
    expect(Object.keys(HARNESS_SCREENS)).toEqual(
      expect.arrayContaining(['hr-orders', 'hr-orders-empty', 'hr-order-draft', 'hr-order-cancelling']),
    )
  })

  it('the screen of the cancelling order opens the reason and the basis of the cancellation', async () => {
    renderHarness('hr-order-cancelling')
    await waitFor(() => expect(cancelReason()).toBeTruthy(), WAIT)
    await waitFor(() => expect(cancelBasis()).toBeTruthy(), WAIT)
  }, TEST_TIMEOUT)

  it('the screen of the approved order keeps the cancelling section closed', async () => {
    renderHarness('hr-order-approved')
    expect(await screen.findByTestId('hr-order-cancel', undefined, WAIT)).toBeTruthy()
    expect(cancelReason()).toBeNull()
  }, TEST_TIMEOUT)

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
    const notice = await screen.findByTestId('list-truncated', undefined, WAIT)
    expect(notice.textContent).toContain('Only the first 500 orders are shown.')
  }, TEST_TIMEOUT)

  it('the register shows the banner of the load error with its retry', async () => {
    renderHarness('hr-orders-error')
    expect(await screen.findByText('The order register could not be loaded.', undefined, WAIT)).toBeTruthy()
    expect(await screen.findByText('Try again', undefined, WAIT)).toBeTruthy()
  }, TEST_TIMEOUT)

  it('the register shows the missing permission when the server refuses the list', async () => {
    renderHarness('hr-orders-denied')
    expect(await screen.findByTestId('permission-denied', undefined, WAIT)).toBeTruthy()
  }, TEST_TIMEOUT)

  it('the order shows the missing permission when the server refuses the order', async () => {
    renderHarness('hr-order-denied')
    expect(await screen.findByTestId('permission-denied', undefined, WAIT)).toBeTruthy()
  }, TEST_TIMEOUT)

  it('the order refuses the save without a basis under the field', async () => {
    renderHarness('hr-order-refusal')
    await waitFor(() => expect(document.querySelector('.lf-error')?.textContent).toBe('Write the basis of the order.'), WAIT)
  }, TEST_TIMEOUT)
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
    const banner = await screen.findByText('The departments of the company could not be read.', undefined, WAIT)
    expect(banner.closest('[role="alert"]')).toBeTruthy()
    // the banner of the units and the banner of the positions, each with its own retry
    await waitFor(() => expect(screen.getAllByRole('button', { name: 'Retry' }).length).toBe(2), WAIT)
  }, TEST_TIMEOUT)

  it('the refusal of the server is a banner with the sentence of the check of the placement', async () => {
    renderHarness('hr-order-transfer-refusal')
    // The press of the harness can land before the form is filled, and then the screen refuses the
    // empty basis under its field, sends nothing and the banner of the server never comes. The
    // press of the test waits for the filled form.
    await pressTheSaveOfAFilledOrder()
    expect(
      await screen.findByText(
        'The transfer changes nothing: the employee is already in that department and in that position.',
        undefined,
        WAIT,
      ),
    ).toBeTruthy()
    // The cause is the refusal of the server: the screen refused nothing itself under a field.
    expect(document.querySelector('.lf-error')).toBeNull()
  }, TEST_TIMEOUT)

  it('the empty date the move begins is named under its field', async () => {
    renderHarness('hr-order-transfer-no-date')
    // The same press as above: the press of the harness can land before the form is filled, and
    // then the screen names the empty basis under its field instead of the empty date.
    await pressTheSaveOfAFilledOrder()
    await waitFor(
      () => expect(document.querySelector('.lf-error')?.textContent).toBe('Write the date the move begins.'),
      WAIT,
    )
  }, TEST_TIMEOUT)

  it('the print menu of the approved transfer opens the choices of the format and the language', async () => {
    renderHarness('hr-order-transfer-print-menu')
    expect(await screen.findByTestId('hr-order-print-pdf-ru', undefined, WAIT)).toBeTruthy()
    expect(await screen.findByTestId('hr-order-print-docx-kk', undefined, WAIT)).toBeTruthy()
  }, TEST_TIMEOUT)

  it('the menu of the new orders offers the transfer', async () => {
    renderHarness('hr-orders-new-menu')
    expect(await screen.findByText('Transfer', undefined, WAIT)).toBeTruthy()
  }, TEST_TIMEOUT)

  it('the menu of the empty forms offers the form of the transfer', async () => {
    renderHarness('hr-orders-print-empty')
    // the menu of the shared print action lists the NAMES of the forms (REQ-938): the entry of the
    // transfer carries no format and no language
    expect(await screen.findByTestId('hr-orders-print-empty-transfer', undefined, WAIT)).toBeTruthy()
  }, TEST_TIMEOUT)
})
