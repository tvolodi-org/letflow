// @vitest-environment jsdom
/** REQ-964: the harness screens of the shared picker draw the states of the design system: the closed field, the
 *  open list with the active row, the search that matched nothing, the empty list (the prerequisite), the loading
 *  state and the load error. */
import { afterEach, describe, expect, it } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, render, screen } from '@testing-library/react'
import { MemoryRouter, Route, Routes } from 'react-router-dom'
import { HarnessPage } from '../HarnessPage'
import { HARNESS_SCREENS } from '../registry'

expect.extend(jestDomMatchers)

/** The harness screen, mounted the way the screenshot tool mounts it. The state of the harness is a parameter of
 *  the route (`?state=`), so the loading state and the load error are screens of the same family. */
function renderHarness(screenName: string, state = 'default') {
  return render(
    <MemoryRouter initialEntries={[`/__harness/${screenName}?state=${state}`]}>
      <Routes>
        <Route path="/__harness/:screen/*" element={<HarnessPage />} />
      </Routes>
    </MemoryRouter>,
  )
}

afterEach(() => cleanup())

describe('the harness screens of the picker', () => {
  it('registers the screens', () => {
    expect(Object.keys(HARNESS_SCREENS)).toEqual(
      expect.arrayContaining(['ref-picker-states', 'ref-picker-server']),
    )
  })

  it('the screen of the states shows the chosen value, the code-first display and the open list', async () => {
    renderHarness('ref-picker-states')
    const inputs = await screen.findAllByTestId('ref-picker-input')
    expect(inputs).toHaveLength(6)
    // The chosen value is shown in the display of the kind: the name first, the code small.
    expect(inputs[0]).toHaveValue('Central warehouse – RACK-01')
    // The display codeName shows the code first.
    expect(inputs[3]).toHaveValue('RACK-03 – Long-term storage')
    // The open list of the last picker: the rows are the options of the screen.
    const rows = await screen.findAllByRole('option')
    expect(rows.length).toBeGreaterThan(0)
    expect(rows[0]).toHaveTextContent('Central warehouse')
  })

  it('the screen of the states shows the search that matched nothing and the empty list', async () => {
    renderHarness('ref-picker-states')
    // The search that matched nothing: the shared empty state of the kind noMatch.
    const noMatch = await screen.findByTestId('ref-picker-no-match')
    expect(noMatch).toHaveAttribute('data-kind', 'noMatch')
    expect(noMatch).toHaveTextContent('Nothing found')
    expect(screen.getByTestId('ref-picker-clear-search')).toBeInTheDocument()
    // The empty list: the shared empty state of the kind prerequisite, with the words of the screen.
    const empty = screen.getByTestId('ref-picker-empty')
    expect(empty).toHaveAttribute('data-kind', 'prerequisite')
    expect(empty).toHaveTextContent('No place is registered')
    expect(empty).toHaveTextContent('A document needs a place')
    // The state stands under the control as well: a screen whose list holds nothing to choose says
    // so without a click (the open list of the picker above covers its own copy).
    const under = await screen.findAllByTestId('ref-picker-empty-under-control')
    expect(under).toHaveLength(2)
    for (const state of under) {
      expect(state).toHaveAttribute('data-kind', 'prerequisite')
      expect(state).toHaveTextContent('No place is registered')
      expect(state).toHaveTextContent('A document needs a place')
    }
  })

  it('the screen of the server shows the list the picker loads from the server', async () => {
    renderHarness('ref-picker-server')
    const rows = await screen.findAllByRole('option')
    expect(rows).toHaveLength(3)
    expect(rows[0]).toHaveTextContent('Central warehouse')
    expect(rows[0]).toHaveTextContent('RACK-01')
  })

  it('the screen of the server shows the loading state', async () => {
    renderHarness('ref-picker-server', 'loading')
    expect(await screen.findByTestId('ref-picker-loading')).toHaveTextContent('Loading content')
  })

  it('the screen of the server shows the load error, with the action that tries again', async () => {
    renderHarness('ref-picker-server', 'error')
    const error = await screen.findByTestId('ref-picker-error')
    expect(error).toHaveTextContent('Something went wrong loading this content.')
    expect(screen.getByTestId('ref-picker-retry')).toBeInTheDocument()
  })
})
