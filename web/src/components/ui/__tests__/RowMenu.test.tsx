// @vitest-environment jsdom
/** T-5434 — the shared row menu (components/ui/RowMenu.tsx). */
import { afterEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react'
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
