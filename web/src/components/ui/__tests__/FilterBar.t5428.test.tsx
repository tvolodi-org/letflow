// @vitest-environment jsdom
/** T-5428 (platform rule 29c): the filter bar of a phone keeps the search visible and puts every other
 *  control behind one button "Filters (2)" - the number being the active filters. The sheet is the
 *  shared dialog with the same controls; "Show" closes it and "Clear filters" clears. The chips of the
 *  active filters are not repeated on the page. */
import { afterEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, render, screen } from '@testing-library/react'
import { useUiLocaleStore } from '@/i18n/uiLocaleStore'
import { FilterBar } from '../FilterBar'

expect.extend(jestDomMatchers)

function phoneWindow(phone: boolean) {
  vi.stubGlobal('matchMedia', (query: string) => ({
    matches: phone && query.includes('640px'),
    media: query,
    onchange: null,
    addEventListener: vi.fn(),
    removeEventListener: vi.fn(),
    dispatchEvent: vi.fn(),
  }))
}

afterEach(() => {
  cleanup()
  vi.unstubAllGlobals()
})

const bar = (onClear?: () => void) => (
  <FilterBar
    search={<input data-testid="search" placeholder="Search" />}
    onClear={onClear}
    activeCount={2}
    activeChips={[
      { id: 'kind', label: 'Kind: receipt' },
      { id: 'state', label: 'State: draft' },
    ]}
  >
    <select data-testid="kind" aria-label="Kind">
      <option value="">All</option>
      <option value="receipt">Receipt</option>
    </select>
  </FilterBar>
)

describe('T-5428 FilterBar on a phone', () => {
  it('keeps the search and puts the other filters behind one button with the number of the active ones', () => {
    phoneWindow(true)
    render(bar())

    expect(screen.getByTestId('search')).toBeInTheDocument()
    expect(screen.queryByTestId('kind')).toBeNull()
    const button = screen.getByTestId('filter-bar-filters')
    expect(button).toHaveTextContent('Filters (2)')
    // the chips of the active filters are not repeated on the page
    expect(screen.queryByTestId('filter-bar-chip')).toBeNull()
    expect(screen.queryByTestId('filter-bar-count')).toBeNull()
  })

  it('the button opens the sheet with the same controls, and "Show" closes it', () => {
    phoneWindow(true)
    render(bar())

    fireEvent.click(screen.getByTestId('filter-bar-filters'))
    expect(screen.getByTestId('filter-bar-sheet')).toBeInTheDocument()
    expect(screen.getByTestId('kind')).toBeInTheDocument()

    fireEvent.click(screen.getByTestId('filter-bar-sheet-confirm'))
    expect(screen.queryByTestId('filter-bar-sheet')).toBeNull()
  })

  it('"Clear filters" of the sheet clears the filters', () => {
    phoneWindow(true)
    const onClear = vi.fn()
    render(bar(onClear))

    fireEvent.click(screen.getByTestId('filter-bar-filters'))
    fireEvent.click(screen.getByTestId('filter-bar-sheet-clear'))
    expect(onClear).toHaveBeenCalledTimes(1)
  })

  it('without an active filter the button has no number', () => {
    phoneWindow(true)
    render(
      <FilterBar search={<input data-testid="search" />}>
        <select data-testid="kind" aria-label="Kind" />
      </FilterBar>,
    )

    expect(screen.getByTestId('filter-bar-filters')).toHaveTextContent('Filters')
    expect(screen.getByTestId('filter-bar-filters')).not.toHaveTextContent('(')
  })
})

describe('T-5428 FilterBar on a desktop', () => {
  it('shows the filters, the chips and the clear action in the bar', () => {
    phoneWindow(false)
    const onClear = vi.fn()
    render(bar(onClear))

    expect(screen.getByTestId('search')).toBeInTheDocument()
    expect(screen.getByTestId('kind')).toBeInTheDocument()
    expect(screen.getAllByTestId('filter-bar-chip')[0]).toHaveTextContent('Kind: receipt')
    expect(screen.queryByTestId('filter-bar-filters')).toBeNull()
    fireEvent.click(screen.getByTestId('filter-bar-clear'))
    expect(onClear).toHaveBeenCalledTimes(1)
  })

  it('the words of the bar come from the catalogue of the language of the screen', () => {
    // The name of the button that removes a chip is the accessible name of that button: an English
    // default would speak English on a Russian or a Kazakh screen.
    useUiLocaleStore.getState().setLocaleTransient('ru')
    phoneWindow(false)
    render(bar(vi.fn()))

    expect(screen.getByTestId('filter-bar-clear')).toHaveTextContent('Очистить фильтры')
    const remove = screen.getAllByTestId('filter-bar-chip')[0].querySelector('button')
    expect(remove?.getAttribute('aria-label')).toBe('Убрать фильтр: Kind: receipt')
  })
})
