// @vitest-environment jsdom
/**
 * T-4555 (owner D-276 point 1): the harness screens of the "Roles and permissions" card.
 *
 * The screens of the HR state pick the tenant administrator role the way the user picks it -- the native setter of
 * the select and the change event the browser sends -- because the headless shot tool cannot click. The
 * screen holds the ready signal until the card has drawn the boxes of the picked role, so the shot shows the
 * HR permission box and not the card before the pick.
 */
import { afterEach, describe, expect, it } from 'vitest'
import { cleanup, render, screen, waitFor } from '@testing-library/react'
import { MemoryRouter, Route, Routes } from 'react-router-dom'
import { HarnessPage } from '../HarnessPage'
import { HARNESS_SCREENS } from '../registry'
import { TENANT_ADMIN_ROLE } from '@/auth/access'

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

describe('the harness screens of the roles and permissions card', () => {
  it('registers the screens of the HR state', () => {
    expect(Object.keys(HARNESS_SCREENS)).toEqual(
      expect.arrayContaining(['role-grant', 'role-grant-hr', 'role-grant-hr-unticked']),
    )
  })

  it('the screen of the HR state picks the tenant administrator role and shows the ticked HR box', async () => {
    renderHarness('role-grant-hr')
    const picker = (await screen.findByRole('combobox')) as HTMLSelectElement
    await waitFor(() => expect(picker.value).toBe(TENANT_ADMIN_ROLE))

    const hr = (await screen.findByTestId('grant-HrAccess')) as HTMLInputElement
    expect(hr.checked).toBe(true)
    // The label of the box is the long one of the message catalogue (the state a user has to read).
    expect(screen.getByText('Work with HR: employee cards, orders and time sheets')).toBeTruthy()
    // The second HR permission of the same role is there too, and it is not ticked.
    const sign = (await screen.findByTestId('grant-HrOrdersSignRead')) as HTMLInputElement
    expect(sign.checked).toBe(false)
  })

  it('the screen before the grant shows the empty HR boxes', async () => {
    renderHarness('role-grant-hr-unticked')
    const picker = (await screen.findByRole('combobox')) as HTMLSelectElement
    await waitFor(() => expect(picker.value).toBe(TENANT_ADMIN_ROLE))

    expect(((await screen.findByTestId('grant-HrAccess')) as HTMLInputElement).checked).toBe(false)
    expect(((await screen.findByTestId('grant-HrOrdersSignRead')) as HTMLInputElement).checked).toBe(false)
  })
})
