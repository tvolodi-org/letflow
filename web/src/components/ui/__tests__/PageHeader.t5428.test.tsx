// @vitest-environment jsdom
/** T-5428 (platform rule 29a): the header of a converted page on a phone is one row - the title, the one
 *  main button and the "⋯" menu of the further actions. The eyebrow and the lede are not shown there.
 *  A page that is not converted keeps today's look. */
import { afterEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, render, screen } from '@testing-library/react'
import { PageHeader } from '../PageHeader'

expect.extend(jestDomMatchers)

/** The window of a phone (640 px and less) or of a desktop. */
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

describe('T-5428 PageHeader on a phone', () => {
  it('shows the title, the one main button and the "⋯" menu, and not the eyebrow and the lede', () => {
    phoneWindow(true)
    render(
      <PageHeader
        eyebrow="Stock"
        title="Documents"
        lede="The documents of the company."
        primary={<button type="button">New</button>}
        more={<button type="button">Help</button>}
      />,
    )

    expect(screen.getByTestId('page-header')).toHaveTextContent('Documents')
    expect(screen.queryByText('Stock')).toBeNull()
    expect(screen.queryByText('The documents of the company.')).toBeNull()
    // the main button stays on the page, the further actions do not
    expect(screen.getByRole('button', { name: 'New' })).toBeInTheDocument()
    expect(screen.queryByRole('button', { name: 'Help' })).toBeNull()
    expect(screen.getByTestId('page-header-more')).toBeInTheDocument()
  })

  it('the "⋯" menu opens the further actions', () => {
    phoneWindow(true)
    render(<PageHeader title="Documents" primary={<button type="button">New</button>} more={<button type="button">Help</button>} />)

    expect(screen.queryByRole('button', { name: 'Help' })).toBeNull()
    fireEvent.click(screen.getByTestId('page-header-more'))
    expect(screen.getByRole('button', { name: 'Help' })).toBeInTheDocument()
  })

  it('a page that is not converted keeps today\'s look', () => {
    phoneWindow(true)
    render(<PageHeader eyebrow="Stock" title="Documents" lede="The documents of the company." actions={<button type="button">Print</button>} />)

    expect(screen.getByText('Stock')).toBeInTheDocument()
    expect(screen.getByText('The documents of the company.')).toBeInTheDocument()
    expect(screen.getByRole('button', { name: 'Print' })).toBeInTheDocument()
    expect(screen.queryByTestId('page-header-more')).toBeNull()
  })
})

describe('T-5428 the "⋯" menu of the header is a menu of R5', () => {
  const header = (help: () => void) => (
    <PageHeader title="Documents" primary={<button type="button">New</button>} more={<button type="button" onClick={help}>Help</button>} />
  )

  it('the trigger says it opens a menu, and the popup is a menu with menu items', () => {
    phoneWindow(true)
    render(header(() => {}))

    const trigger = screen.getByTestId('page-header-more')
    expect(trigger).toHaveAttribute('aria-haspopup', 'menu')
    expect(trigger).toHaveAttribute('aria-expanded', 'false')

    fireEvent.click(trigger)
    expect(trigger).toHaveAttribute('aria-expanded', 'true')
    const menu = screen.getByRole('menu')
    expect(menu).toHaveAttribute('aria-label', trigger.getAttribute('aria-label'))
    expect(screen.getByRole('menuitem')).toBeInTheDocument()
  })

  it('the keyboard opens the menu and reaches an item: the arrow key gives the focus to it and Enter chooses it', () => {
    phoneWindow(true)
    const help = vi.fn()
    render(header(help))

    const trigger = screen.getByTestId('page-header-more')
    trigger.focus()
    fireEvent.keyDown(trigger, { key: 'ArrowDown' })

    const item = screen.getByRole('menuitem')
    expect(document.activeElement).toBe(item)

    fireEvent.keyDown(item, { key: 'Enter' })
    expect(help).toHaveBeenCalledTimes(1)
  })

  it('the arrows walk over the items, Home and End jump to the first and the last', () => {
    phoneWindow(true)
    render(header(() => {}))

    const trigger = screen.getByTestId('page-header-more')
    trigger.focus()
    fireEvent.keyDown(trigger, { key: 'ArrowUp' })
    const items = screen.getAllByRole('menuitem')
    expect(document.activeElement).toBe(items[items.length - 1])

    fireEvent.keyDown(document.activeElement as HTMLElement, { key: 'Home' })
    expect(document.activeElement).toBe(items[0])

    fireEvent.keyDown(document.activeElement as HTMLElement, { key: 'End' })
    expect(document.activeElement).toBe(items[items.length - 1])

    fireEvent.keyDown(document.activeElement as HTMLElement, { key: 'ArrowDown' })
    expect(document.activeElement).toBe(items[0])
  })

  it('Escape closes the menu and gives the focus back to the trigger', () => {
    phoneWindow(true)
    render(header(() => {}))

    const trigger = screen.getByTestId('page-header-more')
    trigger.focus()
    fireEvent.keyDown(trigger, { key: 'ArrowDown' })
    expect(trigger).toHaveAttribute('aria-expanded', 'true')

    fireEvent.keyDown(screen.getByRole('menuitem'), { key: 'Escape' })
    expect(trigger).toHaveAttribute('aria-expanded', 'false')
    expect(trigger).toHaveFocus()
  })
})

describe('T-5428 PageHeader on a desktop', () => {
  it('shows the eyebrow, the lede and both actions in a row', () => {
    phoneWindow(false)
    render(
      <PageHeader
        eyebrow="Stock"
        title="Documents"
        lede="The documents of the company."
        primary={<button type="button">New</button>}
        more={<button type="button">Help</button>}
      />,
    )

    expect(screen.getByText('Stock')).toBeInTheDocument()
    expect(screen.getByText('The documents of the company.')).toBeInTheDocument()
    expect(screen.getByRole('button', { name: 'New' })).toBeInTheDocument()
    expect(screen.getByRole('button', { name: 'Help' })).toBeInTheDocument()
    expect(screen.queryByTestId('page-header-more')).toBeNull()
  })

  it('the primary action stands last (R1 of docs/design-system/page-header-actions.md)', () => {
    phoneWindow(false)
    render(<PageHeader title="Documents" primary={<button type="button">New</button>} more={<button type="button">Help</button>} />)

    // The further actions (the help link) come first, the primary action is right-most. The container
    // is a plain flex row, so the order of the DOM is the order on the screen.
    const actions = screen.getByTestId('page-header-actions')
    expect(Array.from(actions.children).map((el) => el.textContent)).toEqual(['Help', 'New'])
  })
})
