// @vitest-environment jsdom
/** REQ-961: the harness screens of the required fields: the summary of a long form at the top of the
 *  form, the error of a wrong field under its field and the answer of the server that refuses one field. */
import { afterEach, describe, expect, it } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, render, screen, waitFor } from '@testing-library/react'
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

describe('the harness screens of the required fields', () => {
  it('registers the two screens', () => {
    expect(Object.keys(HARNESS_SCREENS)).toEqual(
      expect.arrayContaining(['locations-create-invalid', 'org-legal-create-invalid', 'org-positions-name-limit']),
    )
  })

  it('the create form of a location with a press on Save shows the summary and the error of every wrong field', async () => {
    renderHarness('locations-create-invalid')
    // the summary of the long form stands at the top of the form
    expect(await screen.findByTestId('form-error-summary')).toBeTruthy()
    expect(screen.getByText('Fix 3 fields to save')).toBeInTheDocument()
    // the error of a wrong field names the field (the summary names it too)
    expect(screen.getAllByText('Code: enter a value').length).toBeGreaterThan(0)
    expect(screen.getAllByText('Name: enter a value').length).toBeGreaterThan(0)
    // the focus is on the first wrong field
    await waitFor(() => expect(document.activeElement).toBe(screen.getByLabelText(/^Code/)))
  })

  it('the create form of a legal company with a refusal of the server shows the error of that field', async () => {
    renderHarness('org-legal-create-invalid')
    expect(await screen.findByText('Name: this value is not accepted.')).toBeInTheDocument()
    // the banner of the write says where to look, not the reason of the field again (T-5435)
    expect(screen.getByRole('alert')).toHaveTextContent('Check the marked fields.')
  })

  it('the form of a position with an emptied name says what the field allows', async () => {
    renderHarness('org-positions-name-limit')
    // the error of the name field names the limit of the field (200 characters, the number the input
    // carries and the rule of the server refuses with): it says what is allowed (T-5435)
    await waitFor(() =>
      expect(screen.getAllByText('Name: enter 1 to 200 characters').length).toBeGreaterThan(0),
    )
  })
})
