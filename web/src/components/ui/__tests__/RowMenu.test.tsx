// @vitest-environment jsdom
/** T-5434 — the shared row menu (components/ui/RowMenu.tsx). */
import { afterEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { act, cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react'
import { RowMenu, type RowMenuItem } from '../RowMenu'
import { useUiLocaleStore } from '@/i18n/uiLocaleStore'

expect.extend(jestDomMatchers)
afterEach(() => {
  cleanup()
  useUiLocaleStore.getState().setLocaleTransient('en')
})

const items = (run: (id: string) => void): RowMenuItem[] => [
  { id: 'remove', label: 'Delete', danger: true, onSelect: () => run('remove') },
  { id: 'copy', label: 'Copy', onSelect: () => run('copy') },
  { id: 'archive', label: 'Archive', lockedReason: 'Not yet.', onSelect: () => run('archive') },
]
const trigger = () => screen.getByRole('button', { name: 'Actions: Row 1' })

describe('RowMenu', () => {
  it.each([
    ['ru', 'Действия: Row 1'],
    ['kk', 'Әрекеттер: Row 1'],
  ] as const)('%s: the trigger is named for the row', (locale, name) => {
    useUiLocaleStore.getState().setLocaleTransient(locale)
    render(<RowMenu row="Row 1" items={items(() => {})} />)
    expect(screen.getByRole('button', { name })).toBeInTheDocument()
  })

  it('draws dangerous actions last, after a line, and keeps a locked one with its reason', () => {
    const run = vi.fn()
    render(<RowMenu row="Row 1" items={items(run)} />)
    fireEvent.click(trigger())
    const menu = screen.getByRole('menu')
    expect([...menu.children].map((c) => c.getAttribute('role') === 'separator' ? '-' : c.textContent)).toEqual(['Copy', 'ArchiveNot yet.', '-', 'Delete'])
    expect(screen.getByRole('menuitem', { name: 'Delete' })).toHaveClass('lf-rowmenu__item--danger')
    const locked = screen.getByRole('menuitem', { name: /Archive/ })
    expect(locked).toHaveAttribute('aria-disabled', 'true')
    fireEvent.click(locked)
    expect(run).not.toHaveBeenCalled()
    expect(screen.getByRole('menu')).toBeInTheDocument()
  })

  it('keyboard: ArrowDown opens on the first item, arrows move, Enter picks, Escape returns to the trigger', async () => {
    const run = vi.fn()
    render(<RowMenu row="Row 1" items={items(run)} />)
    trigger().focus()
    fireEvent.keyDown(trigger(), { key: 'ArrowDown' })
    const copy = screen.getByRole('menuitem', { name: 'Copy' })
    await waitFor(() => expect(copy).toHaveFocus())
    fireEvent.keyDown(copy, { key: 'ArrowUp' })
    expect(screen.getByRole('menuitem', { name: 'Delete' })).toHaveFocus()
    fireEvent.keyDown(document.activeElement!, { key: 'Escape' })
    expect(screen.queryByRole('menu')).toBeNull()
    expect(trigger()).toHaveFocus()
    fireEvent.click(trigger())
    // jsdom has no default action for Enter on a link: a browser turns it into this click.
    fireEvent.click(screen.getByRole('menuitem', { name: 'Copy' }))
    expect(run).toHaveBeenCalledWith('copy')
    expect(screen.queryByRole('menu')).toBeNull()
    expect(trigger()).toHaveFocus()
  })

  it('a busy action is locked and says why in words (owner checklist 23)', () => {
    const run = vi.fn()
    render(<RowMenu row="Row 1" items={[{ id: 'copy', label: 'Copy', busy: true, onSelect: () => run('copy') }]} />)
    fireEvent.click(trigger())
    const busy = screen.getByRole('menuitem', { name: /Copy/ })
    expect(busy).toHaveAttribute('aria-disabled', 'true')
    expect(busy).toHaveTextContent('Working…')
    fireEvent.click(busy)
    expect(run).not.toHaveBeenCalled()
  })

  it('a mousedown inside the popup keeps it open, outside closes it; no items draws nothing', () => {
    const { container, rerender } = render(<RowMenu row="Row 1" items={items(() => {})} />)
    fireEvent.click(trigger())
    fireEvent.mouseDown(screen.getByRole('menu'))
    expect(screen.getByRole('menu')).toBeInTheDocument()
    fireEvent.mouseDown(document.body)
    expect(screen.queryByRole('menu')).toBeNull()
    rerender(<RowMenu row="Row 1" items={[]} />)
    expect(container).toBeEmptyDOMElement()
  })
})

describe('PortalMenu placement (T-5434)', () => {
  it('places the popup again when its content grows after it opened', () => {
    let resized: (() => void) | undefined
    vi.stubGlobal(
      'ResizeObserver',
      class {
        constructor(cb: () => void) {
          resized = cb
        }
        observe() {}
        disconnect() {}
      },
    )
    // a window of 390 px, the trigger in its middle; the popup is narrow first and wide once the facts are read
    let width = 200
    const rect = vi.spyOn(HTMLElement.prototype, 'getBoundingClientRect').mockImplementation(function (this: HTMLElement) {
      const menu = this.getAttribute('role') === 'menu'
      return { left: 131, right: 175, top: 200, bottom: 244, width: menu ? width : 44, height: 44, x: 131, y: 200, toJSON: () => ({}) }
    })
    const inner = window.innerWidth
    window.innerWidth = 390
    render(<RowMenu row="Row 1" items={items(() => {})} />)
    fireEvent.click(trigger())
    const popup = screen.getByTestId('portal-menu')
    expect(popup.style.left).toBe('131px')
    width = 360
    act(() => resized?.())
    expect(popup.style.left).toBe('22px')
    window.innerWidth = inner
    rect.mockRestore()
    vi.unstubAllGlobals()
  })
})

describe('RowMenu stays on the screen (T-5434, after the one look, point 1)', () => {
  // a phone of 390 x 844; the trigger's top and the menu's content height are the case
  function open(triggerTop: number, height: number) {
    const rect = vi.spyOn(HTMLElement.prototype, 'getBoundingClientRect').mockImplementation(function (this: HTMLElement) {
      const menu = this.getAttribute('role') === 'menu'
      return { left: 340, right: 384, top: triggerTop, bottom: triggerTop + 44, width: menu ? 360 : 44, height: 44, x: 340, y: triggerTop, toJSON: () => ({}) }
    })
    const content = vi.spyOn(HTMLElement.prototype, 'scrollHeight', 'get').mockReturnValue(height)
    const { innerWidth, innerHeight } = window
    Object.assign(window, { innerWidth: 390, innerHeight: 844 })
    render(<RowMenu row="Row 1" items={items(() => {})} />)
    fireEvent.click(trigger())
    const popup = screen.getByTestId('portal-menu')
    const placed = { left: popup.style.left, top: popup.style.top, maxHeight: screen.getByRole('menu').style.maxHeight }
    Object.assign(window, { innerWidth, innerHeight })
    rect.mockRestore()
    content.mockRestore()
    return placed
  }

  it('opens under the trigger when there is room, 8 px from the right edge', () => {
    expect(open(100, 200)).toEqual({ left: '22px', top: '150px', maxHeight: '686px' })
  })

  it('opens upwards when there is no room below', () => {
    expect(open(760, 200)).toEqual({ left: '22px', top: '554px', maxHeight: '746px' })
  })

  it('a menu taller than both sides takes the larger one and stays 8 px from the top', () => {
    expect(open(600, 900)).toEqual({ left: '22px', top: '8px', maxHeight: '586px' })
  })
})
