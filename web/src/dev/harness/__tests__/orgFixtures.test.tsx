// @vitest-environment jsdom
/** S1: the org screens' fixtures render through the harness, in the language the harness gives. */
import { afterEach, describe, expect, it } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, render, screen, waitFor, within } from '@testing-library/react'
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

describe('org harness screens', () => {
  it('registers the five screens', () => {
    expect(Object.keys(HARNESS_SCREENS)).toEqual(expect.arrayContaining(['org-legal', 'org-sites', 'org-units', 'org-positions', 'org-employees']))
  })

  it('org-units shows the tree and opens a unit in the panel', async () => {
    renderHarness('org-units')
    expect(await screen.findByRole('tree')).toBeTruthy()
    expect((await screen.findByTestId('detail-header')).textContent).toContain('Accounting')
  })

  it('org-positions and org-employees open a record in the panel', async () => {
    renderHarness('org-positions')
    expect((await screen.findByTestId('detail-header')).textContent).toContain('Chief accountant')
    cleanup()
    renderHarness('org-employees')
    expect((await screen.findByTestId('detail-header')).textContent).toContain('Aigerim Sarsenova')
  })

  it('org-units-new-child opens the create-child form with the parent company pre-filled', async () => {
    renderHarness('org-units-new-child')
    // REQ-961: the label of a required field carries the mark and the word of the required state,
    // so the query of the label is an anchored pattern.
    const company = (await screen.findByLabelText(/^Legal company/)) as HTMLSelectElement
    await waitFor(() => expect(company.value).not.toBe(''))
  })

  it('the create-child form of a unit marks the fields the server refuses without (REQ-961)', async () => {
    renderHarness('org-units-new-child')
    const form = await screen.findByRole('form')
    // the server refuses a unit without a code, a name, a company and a site: the four carry the mark
    expect(within(form).getByLabelText(/^Code/)).toHaveAttribute('aria-required', 'true')
    expect(within(form).getByLabelText(/^Name/)).toHaveAttribute('aria-required', 'true')
    expect(within(form).getByLabelText(/^Legal company/)).toHaveAttribute('aria-required', 'true')
    expect(within(form).getByLabelText(/^Site/)).toHaveAttribute('aria-required', 'true')
    // the parent unit is optional: it carries no mark
    expect(within(form).getByLabelText(/^Parent department/)).not.toHaveAttribute('aria-required')
  })

  it('org-legal renders in Russian', async () => {
    renderHarness('org-legal', '?lang=ru')
    expect((await screen.findByRole('heading', { level: 1 })).textContent).toBe('Юридические лица')
  })

  it('the empty state shows the empty list with its action', async () => {
    renderHarness('org-sites', '?state=empty')
    expect(await screen.findByTestId('org-empty')).toBeTruthy()
  })

  it('org-employees-search holds the typed text and shows the clear button', async () => {
    renderHarness('org-employees-search')
    const field = await screen.findByTestId('org-search')
    await waitFor(() => expect((field as HTMLInputElement).value).toBe('Aigerim'))
    expect(await screen.findByTestId('org-search-clear')).toBeTruthy()
  })

  it('org-employees-no-match shows the no-match state with the typed text', async () => {
    renderHarness('org-employees-no-match')
    await waitFor(() => expect((screen.getByTestId('org-search') as HTMLInputElement).value).toBe('zzz'))
    expect((await screen.findByTestId('org-no-match')).textContent).toContain('zzz')
  })

  it('the empty pickers of the three forms are registered and say what is missing', async () => {
    expect(Object.keys(HARNESS_SCREENS)).toEqual(
      expect.arrayContaining(['org-sites-empty-refs', 'org-positions-empty-refs', 'org-employees-empty-refs']),
    )
    renderHarness('org-sites-empty-refs', '?state=empty')
    const empty = await screen.findByTestId(/^org-field-.*-empty$/)
    expect(empty.textContent).toContain('There is no legal company to choose.')
    expect(empty.querySelector('a')?.getAttribute('href')).toBe('/admin/org/legal-entities')
    cleanup()
    renderHarness('org-employees-empty-refs', '?state=empty')
    // the picker of the user waits for its own list: the empty states come one by one
    await waitFor(() => expect(screen.getAllByTestId(/^org-field-.*-empty$/)).toHaveLength(2))
    const texts = screen
      .getAllByTestId(/^org-field-.*-empty$/)
      .map((e) => e.textContent ?? '')
      .join(' ')
    expect(texts).toContain('An employee belongs to a department.')
    expect(texts).toContain('There is no user to link.')
    // no department is chosen: the position picker says nothing about the positions of a unit
    expect(texts).not.toContain('There is no position in this department yet.')
  })

  it('the employee form with a chosen department says what is missing in the position picker', async () => {
    renderHarness('org-employees-empty-position')
    const empty = await screen.findByTestId(/^org-field-.*-empty$/)
    expect(empty.textContent).toContain('There is no position in this department yet.')
    expect(empty.textContent).toContain('A position is optional.')
    expect(empty.querySelector('a')?.getAttribute('href')).toBe('/admin/org/positions')
  })

  it('the ref-missing screens show the hint that says why the Save is blocked', async () => {
    renderHarness('org-sites-ref-missing')
    expect(await screen.findByText('A legal company is required: pick one.')).toBeTruthy()
  })
})
