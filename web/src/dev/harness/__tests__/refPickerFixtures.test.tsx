// @vitest-environment jsdom
/** REQ-964: the harness screens of the shared picker draw the states of the design system: the closed field
 *  with the chosen value, the code-first display with the error and the hint of the field, the search that
 *  matched nothing, the empty list (the prerequisite), the value that matches no record, the disabled picker,
 *  the loading state, the load error, the busy server, the open list and the list the picker loads from the
 *  server. */
import { afterEach, describe, expect, it } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, render, screen } from '@testing-library/react'
import { MemoryRouter, Route, Routes } from 'react-router-dom'
import { HarnessPage } from '../HarnessPage'
import { HARNESS_SCREENS } from '../registry'

expect.extend(jestDomMatchers)

/** The harness screen, mounted the way the screenshot tool mounts it. The state of the harness is a parameter of
 *  the route (`?state=`). */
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
      expect.arrayContaining(['ref-picker-states', 'ref-picker-states-more', 'ref-picker-server']),
    )
  })

  it.each([
    ['ref-picker-closed', 'Closed warehouse'],
    ['ref-picker-tree', 'Central warehouse / Zone B'],
    ['ref-picker-nothing', 'Nothing found'],
    ['ref-picker-nothing-to-choose', 'There is nothing to choose yet.'],
  ])('the screen %s draws its state', async (name, words) => {
    renderHarness(name)
    expect(Object.keys(HARNESS_SCREENS)).toContain(name)
    if (name === 'ref-picker-closed') {
      expect(await screen.findByDisplayValue('Closed warehouse – RACK-00')).toBeInTheDocument()
    } else expect(await screen.findByText(words)).toBeInTheDocument()
  })

  it('the screen of the states shows the chosen value, the code-first display and the empty states', async () => {
    renderHarness('ref-picker-states')
    const inputs = await screen.findAllByTestId('ref-picker-input')
    expect(inputs).toHaveLength(5)
    // The chosen value is shown in the display of the kind: the name first, the code small.
    expect(inputs[0]).toHaveValue('Central warehouse – RACK-01')
    // The display codeName shows the code first.
    expect(inputs[1]).toHaveValue('RACK-03 – Long-term storage of spare parts and consumables')
    // The error and the hint of the field are the Field's (the error stands in the place of the hint).
    expect(screen.getByText('The place is required')).toBeInTheDocument()
    expect(screen.getByText('Where the goods are stored')).toBeInTheDocument()
    // The search that matched nothing: the shared empty state of the kind noMatch, with the action that
    // clears the search.
    const noMatch = await screen.findByTestId('ref-picker-no-match')
    expect(noMatch).toHaveAttribute('data-kind', 'noMatch')
    expect(noMatch).toHaveTextContent('Nothing found')
    expect(screen.getByTestId('ref-picker-clear-search')).toBeInTheDocument()
    // The empty list: the shared empty state of the kind prerequisite, with the words of the screen and the
    // link to the screen that creates the missing record. It stands under the control.
    const under = screen.getByTestId('ref-picker-empty')
    expect(under).toHaveAttribute('data-kind', 'prerequisite')
    expect(under).toHaveTextContent('No place is registered')
    expect(under).toHaveTextContent('A document needs a place')
    expect(screen.getByText('Create a storage place')).toBeInTheDocument()
  })

  it('the second screen of the states shows the value that matches no record, the disabled picker and the open list', async () => {
    renderHarness('ref-picker-states-more')
    const inputs = await screen.findAllByTestId('ref-picker-input')
    expect(inputs).toHaveLength(7)
    // A stored value that matches no record: the field shows it as unmatched (the rule of the reference).
    expect(inputs[0]).toHaveValue('unmatched: Kazakhstan, old text')
    expect(inputs[0]).toHaveAttribute('data-unmatched', 'true')
    // The disabled picker takes no input.
    expect(inputs[1]).toBeDisabled()
    // The read-only picker keeps its saved value and says why.
    expect(inputs[2]).toHaveAttribute('readonly')
    // The open list of the last picker: the rows are the options of the screen, with a name that is cut.
    const rows = await screen.findAllByRole('option')
    expect(rows.length).toBeGreaterThan(0)
    expect(rows[0]).toHaveTextContent('Central warehouse')
    expect(rows[2]).toHaveTextContent('Long-term storage of spare parts and consumables')
  })

  it('the second screen of the states shows the loading state, the load error and the busy server', async () => {
    renderHarness('ref-picker-states-more')
    expect(await screen.findByTestId('ref-picker-loading')).toHaveTextContent('Loading content')
    const errors = await screen.findAllByTestId('ref-picker-error')
    expect(errors).toHaveLength(2)
    expect(errors[0]).toHaveTextContent('Something went wrong loading this content.')
    expect(errors[1]).toHaveTextContent('The server is busy, try again')
    expect(screen.getAllByTestId('ref-picker-retry')).toHaveLength(2)
  })

  it('the screen of the server shows the list the picker loads from the server, and says that it is partial', async () => {
    renderHarness('ref-picker-server')
    const rows = await screen.findAllByRole('option')
    expect(rows).toHaveLength(3)
    expect(rows[0]).toHaveTextContent('Central warehouse')
    expect(rows[0]).toHaveTextContent('RACK-01')
    expect(await screen.findByTestId('ref-picker-partial')).toHaveTextContent('Only the first rows are shown.')
  })
})
