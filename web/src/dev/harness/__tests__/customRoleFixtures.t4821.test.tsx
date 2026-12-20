// @vitest-environment jsdom
/** T-4821: the harness screens of the custom roles render the states the shots show. */
import { afterEach, describe, expect, it } from 'vitest'
import { cleanup, render, screen } from '@testing-library/react'
import { MemoryRouter, Route, Routes } from 'react-router-dom'
import { HarnessPage } from '../HarnessPage'
import { HARNESS_SCREENS } from '../registry'

function renderHarness(screenName: string) {
  return render(
    <MemoryRouter initialEntries={[`/__harness/${screenName}`]}>
      <Routes><Route path="/__harness/:screen/*" element={<HarnessPage />} /></Routes>
    </MemoryRouter>,
  )
}

afterEach(cleanup)

describe('the harness screens of the custom roles', () => {
  it('registers every screen', () => {
    expect(Object.keys(HARNESS_SCREENS)).toEqual(expect.arrayContaining([
      'custom-roles', 'custom-roles-form', 'custom-roles-edit', 'custom-roles-delete', 'custom-roles-refused',
      'custom-roles-loading', 'custom-roles-loaderror', 'group-role-binding', 'user-custom-roles',
    ]))
  })

  it('the list screen draws the two roles', async () => {
    renderHarness('custom-roles')
    expect(await screen.findByTestId('custom-role-HR clerk')).toBeTruthy()
    expect(screen.getByTestId('custom-role-Asset viewer')).toBeTruthy()
  })

  it('the form screen opens the create form with the HR box ticked', async () => {
    renderHarness('custom-roles-form')
    const box = (await screen.findByTestId('custom-grant-HrAccess')) as HTMLInputElement
    await new Promise((r) => setTimeout(r, 400))
    expect(box.checked).toBe(true)
  })
})
