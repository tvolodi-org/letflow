// @vitest-environment jsdom
/** PortalMenu — T-2020: a long menu stays reachable on a short window (CI e2e P9: Inv-18 items were below the fold). */
import { cleanup, render, screen } from '@testing-library/react'
import { createRef } from 'react'
import { afterEach, describe, expect, it, vi } from 'vitest'
import { PortalMenu } from '../PortalMenu'

afterEach(cleanup)

describe('PortalMenu', () => {
  it('caps the menu height to the window below the trigger and scrolls inside it', () => {
    const anchor = createRef<HTMLButtonElement>()
    const menuRef = createRef<HTMLDivElement>()
    render(
      <>
        <button ref={anchor}>t</button>
        <PortalMenu anchor={anchor} menuRef={menuRef} label="Print">
          <a role="menuitem">one</a>
        </PortalMenu>
      </>,
    )
    const menu = screen.getByRole('menu')
    expect(menu.style.overflowY).toBe('auto')
    expect(parseInt(menu.style.maxHeight, 10)).toBeGreaterThanOrEqual(120)
    expect(parseInt(menu.style.maxHeight, 10)).toBeLessThanOrEqual(window.innerHeight)
  })

  it('align="start" opens to the right of the trigger\'s left edge', () => {
    const anchor = createRef<HTMLButtonElement>()
    const menuRef = createRef<HTMLDivElement>()
    const rect = (over: Partial<DOMRect>) => ({ top: 0, bottom: 30, left: 0, right: 0, width: 0, height: 30, x: 0, y: 0, toJSON: () => ({}), ...over }) as DOMRect
    const spy = vi.spyOn(HTMLElement.prototype, 'getBoundingClientRect').mockImplementation(function (this: HTMLElement) {
      return this.tagName === 'BUTTON' ? rect({ left: 500, right: 580, width: 80 }) : rect({ width: 300 })
    })
    render(
      <>
        <button ref={anchor}>t</button>
        <PortalMenu anchor={anchor} menuRef={menuRef} label="Print" align="start">
          <a role="menuitem">one</a>
        </PortalMenu>
      </>,
    )
    expect(screen.getByTestId('portal-menu').style.left).toBe('500px')
    spy.mockRestore()
  })
})
