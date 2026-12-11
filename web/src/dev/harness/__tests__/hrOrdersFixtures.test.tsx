// @vitest-environment jsdom
/**
 * T-4429: the harness screens of the order screens (row W1 of docs/bp/hr/h2-order-engine.md).
 * `hr-order-cancelling` is the approved order with the cancelling section open: a shot cannot
 * click, so the fixture clicks "Cancel by order" itself (the harness helper of the card screens).
 */
import { afterEach, describe, expect, it } from 'vitest'
import { cleanup, render, screen, waitFor } from '@testing-library/react'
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
})
