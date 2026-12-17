// @vitest-environment jsdom
/**
 * T-4410: the harness screens of the employee screens (row W2 of docs/bp/hr/h1-module-shell.md).
 *
 * The long text is a state a user meets (the design system, rule 3): the values of a card can be long, and
 * neither the cell of the list nor the value of the card may cut them. The dismissed card is a state as
 * well: a dismissed card is read-only (design 4.2, В9), so the screen says so and offers no change.
 *
 * The shots of these two states are the ones of the task folder (`shots/STATE-TABLE.md`).
 */
import { afterEach, describe, expect, it, vi } from 'vitest'
import { cleanup, render, screen, waitFor } from '@testing-library/react'
import { MemoryRouter, Route, Routes } from 'react-router-dom'
import { HarnessPage } from '../HarnessPage'
import { HARNESS_SCREENS } from '../registry'

function renderHarness(screenName: string) {
  return render(
    <MemoryRouter initialEntries={[`/__harness/${screenName}`]}>
      <Routes>
        <Route path="/__harness/:screen/*" element={<HarnessPage />} />
      </Routes>
    </MemoryRouter>,
  )
}

/** The long values of the fixture: a long surname, a long name and a long address. */
const LONG_SURNAME =
  'Zayonchkovskiy-Petrovich-Alexandrovich-Nikolaevich-Maksimovich-Dominikovich-Stanislavovich-Vladimirovich-Antropovich'
const LONG_NAME =
  'Aleksandrovna-Vladimirovna-Konstantinopolovna-Ekaterinovna-Mikhailovna-Antonovna-Belozerskovalnaya-Artemovna'
const LONG_ADDRESS =
  'Republic of Inventedland, Almaty region, Tbilisi microdistrict, Abylai avenue 12345678901234, apartment 98765432109876'

afterEach(() => {
  cleanup()
  document.documentElement.removeAttribute('data-theme')
  document.documentElement.removeAttribute('lang')
})

describe('the harness screens of the employees', () => {
  it('registers the screens of the long text and of the dismissed card', () => {
    expect(Object.keys(HARNESS_SCREENS)).toEqual(
      expect.arrayContaining(['hr-employees-long', 'hr-employee-card-long', 'hr-employee-card-dismissed']),
    )
  })

  it('the list shows the whole long name of the card', async () => {
    renderHarness('hr-employees-long')
    const cell = await screen.findByText(`${LONG_SURNAME} ${LONG_NAME} Inventedovich`)
    expect(cell.textContent).toContain(LONG_SURNAME)
    expect(cell.textContent).toContain(LONG_NAME)
  })

  it('the list opens the card of its first row in the detail pane', async () => {
    // The pane of a wide host opens the first card of the list (the owner checklist: the first item is
    // selected on the first open). The fixture has to serve that card, or the pane of every list screen
    // answers "That employee card does not exist."
    const width = vi.spyOn(HTMLElement.prototype, 'clientWidth', 'get').mockReturnValue(1400)
    try {
      renderHarness('hr-employees')
      const facts = await waitFor(() => {
        const node = screen.getByTestId('hr-employee-card-facts')
        expect(node).toBeTruthy()
        return node
      })
      expect(facts.textContent).toContain('000001')
      expect(facts.textContent).toContain('Testovich')
      expect(screen.queryByText('That employee card does not exist.')).toBeNull()
    } finally {
      width.mockRestore()
    }
  })

  it('the card shows the whole long surname and the whole long address', async () => {
    renderHarness('hr-employee-card-long')
    const facts = await waitFor(() => {
      const node = screen.getByTestId('hr-employee-card-facts')
      expect(node).toBeTruthy()
      return node
    })
    expect(facts.textContent).toContain(LONG_SURNAME)
    expect(facts.textContent).toContain(LONG_NAME)
    expect(facts.textContent).toContain(LONG_ADDRESS)
  })

  it('the states that open a card serve the list of the cards beside the card', async () => {
    // The pane of the list stands beside the card in these four states, so the list has to answer: a list
    // that answers nothing puts the false "That employee card does not exist." on the pane.
    for (const name of [
      'hr-employee-card',
      'hr-employee-card-history',
      'hr-employee-card-long',
      'hr-employee-card-dismissed',
    ]) {
      renderHarness(name)
      await waitFor(() => expect(screen.getAllByText('000001').length).toBeGreaterThan(0))
      expect(screen.queryByText('That employee card does not exist.')).toBeNull()
      cleanup()
    }
  })

  it.each([
    ['hr-dismissal-application', 'hr-dismissal-save'],
    ['hr-dismissal-notice-draft', 'hr-dismissal-approve'],
    ['hr-dismissal-notice-approved', 'hr-dismissal-create-order'],
    ['hr-dismissal-order', 'hr-order-approve'],
  ])('%s renders its state (H4-4)', async (name, testId) => {
    renderHarness(name)
    expect(await screen.findByTestId(testId)).toBeTruthy()
  })

  it('the dismissed card says that it is read-only and offers no change of the card', async () => {
    renderHarness('hr-employee-card-dismissed')
    expect(await screen.findByText('This card is closed: a dismissed card is read-only.')).toBeTruthy()
    expect(screen.queryByTestId('hr-employee-card-edit')).toBeNull()
  })
})
