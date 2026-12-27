// @vitest-environment jsdom
/** REQ-957 — the menu of the person of the shell: the header, the six items, the two radio groups and
 *  the keys of the menu of the product (the cases of NewMenu.test.tsx are the model). */
import { afterEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, render, screen } from '@testing-library/react'
import { MemoryRouter, useLocation } from 'react-router-dom'
import { createRef } from 'react'
import { ACCESS_FIXTURES } from '@/auth/access/fixtures'
import { UserMenu, UserMenuTrigger, userMenuInitials } from '@/components/layout/UserMenu'

expect.extend(jestDomMatchers)
afterEach(() => cleanup())

/** The path of the router: the page a link item of the menu opens. */
function LocationReadout() {
  const location = useLocation()
  return <span data-testid="location">{location.pathname}</span>
}

function setup(over: { roles?: string[]; organisation?: string | null; locale?: 'en' | 'ru' | 'kk' } = {}) {
  const anchor = createRef<HTMLButtonElement>()
  let buttonEl: HTMLButtonElement | null = null
  const buttonRef = (el: HTMLButtonElement | null) => {
    buttonEl = el
  }
  const triggerEl = { get current() { return buttonEl } }
  const pick = {
    locale: vi.fn(),
    theme: vi.fn(),
    resetLayout: vi.fn(),
    signOut: vi.fn(),
    close: vi.fn(),
  }
  render(
    <MemoryRouter>
      <button ref={anchor} data-testid="anchor">
        trigger
      </button>
      <LocationReadout />
      <UserMenuTrigger variant="bar" label="Account menu" displayName="Test User" open={false} onOpen={() => {}} onClose={() => {}} buttonRef={buttonRef} />
      <UserMenu
        open
        anchor={anchor}
        focusOnOpen={null}
        onClose={pick.close}
        displayName="Test User"
        roles={over.roles ?? ACCESS_FIXTURES.tenantAdmin.roles}
        organisation={over.organisation === undefined ? 'Acme Co' : over.organisation}
        locale={over.locale ?? 'en'}
        theme="light"
        onSelectLocale={pick.locale}
        onSelectTheme={pick.theme}
        onResetLayout={pick.resetLayout}
        onSignOut={pick.signOut}
      />
    </MemoryRouter>,
  )
  return { anchor, triggerEl, pick }
}

const drawnItems = () =>
  Array.from(document.querySelectorAll<HTMLElement>('[role="menuitem"], [role="menuitemradio"]')).map((el) =>
    el.getAttribute('data-testid'),
  )

describe('REQ-957 the menu of the person', () => {
  it('draws the header: the name, the role line and the organisation line', () => {
    setup()
    expect(screen.getByTestId('user-menu-header')).toBeInTheDocument()
    expect(screen.getByTestId('user-menu-name')).toHaveTextContent('Test User')
    expect(screen.getByTestId('user-menu-roles')).toHaveTextContent('Role: Organisation administrator')
    expect(screen.getByTestId('user-menu-organisation')).toHaveTextContent('Organisation: Acme Co')
  })

  it('has no role line for a caller with no role, and no organisation line for a session with no name', () => {
    setup({ roles: [], organisation: null })
    expect(screen.queryByTestId('user-menu-roles')).toBeNull()
    expect(screen.queryByTestId('user-menu-organisation')).toBeNull()
    expect(screen.getByTestId('user-menu-header')).toBeInTheDocument()
  })

  it('shows a routing role as it is', () => {
    setup({ roles: ['CUSTOM_ROLE'] })
    expect(screen.getByTestId('user-menu-roles')).toHaveTextContent('CUSTOM_ROLE')
  })

  it('draws the six items in the order of the requirement, the groups in their place', () => {
    setup()
    expect(drawnItems()).toEqual([
      'user-menu-settings',
      'user-menu-reports',
      'user-menu-language-en',
      'user-menu-language-ru',
      'user-menu-language-kk',
      'user-menu-theme-light',
      'user-menu-theme-dark',
      'user-menu-reset-layout',
      'user-menu-sign-out',
    ])
  })

  it('the header is not a menu item and takes no focus', () => {
    setup()
    const header = screen.getByTestId('user-menu-header')
    expect(header.getAttribute('role')).toBeNull()
    expect(header.hasAttribute('tabindex')).toBe(false)
    expect(document.querySelectorAll('[role="menuitemradio"]')).toHaveLength(5)
  })

  it('the language group carries the check on the current locale and the choice closes the menu', () => {
    const { pick, anchor } = setup({ locale: 'ru' })
    expect(screen.getByTestId('user-menu-language-ru')).toHaveAttribute('aria-checked', 'true')
    expect(screen.getByTestId('user-menu-language-en')).toHaveAttribute('aria-checked', 'false')
    fireEvent.click(screen.getByTestId('user-menu-language-en'))
    expect(pick.locale).toHaveBeenCalledWith('en')
    expect(pick.close).toHaveBeenCalled()
    expect(anchor.current).toHaveFocus()
  })

  it('the theme group carries the check on the current theme and the choice closes the menu', () => {
    const { pick } = setup()
    expect(screen.getByTestId('user-menu-theme-light')).toHaveAttribute('aria-checked', 'true')
    expect(screen.getByTestId('user-menu-theme-dark')).toHaveAttribute('aria-checked', 'false')
    fireEvent.click(screen.getByTestId('user-menu-theme-dark'))
    expect(pick.theme).toHaveBeenCalledWith('dark')
    expect(pick.close).toHaveBeenCalled()
  })

  it('the popup is drawn in the body, so no panel of the screen clips it', () => {
    setup()
    const menu = screen.getByRole('menu')
    expect(menu.closest('body')).not.toBeNull()
    expect(menu.parentElement?.parentElement).toBe(document.body)
  })

  it('the arrows move between the items with a wrap, Home and End jump to the ends', () => {
    setup()
    const items = Array.from(document.querySelectorAll<HTMLElement>('[role="menuitem"], [role="menuitemradio"]'))
    items[0]!.focus()
    fireEvent.keyDown(items[0]!, { key: 'ArrowDown' })
    expect(document.activeElement).toBe(items[1])
    fireEvent.keyDown(items[1]!, { key: 'ArrowUp' })
    expect(document.activeElement).toBe(items[0])
    fireEvent.keyDown(items[0]!, { key: 'ArrowUp' })
    expect(document.activeElement).toBe(items[items.length - 1])
    fireEvent.keyDown(items[items.length - 1]!, { key: 'ArrowDown' })
    expect(document.activeElement).toBe(items[0])
    fireEvent.keyDown(items[0]!, { key: 'End' })
    expect(document.activeElement).toBe(items[items.length - 1])
    fireEvent.keyDown(items[items.length - 1]!, { key: 'Home' })
    expect(document.activeElement).toBe(items[0])
  })

  it('Enter and Space choose the item that has the focus', () => {
    const { pick } = setup()
    const reset = screen.getByTestId('user-menu-reset-layout')
    reset.focus()
    fireEvent.keyDown(reset, { key: 'Enter' })
    expect(pick.resetLayout).toHaveBeenCalledTimes(1)
    const signOut = screen.getByTestId('user-menu-sign-out')
    signOut.focus()
    fireEvent.keyDown(signOut, { key: ' ' })
    expect(pick.signOut).toHaveBeenCalledTimes(1)
  })

  it('Enter and Space on a link item open the page the item points at', () => {
    const { pick } = setup()
    const settings = screen.getByTestId('user-menu-settings')
    settings.focus()
    fireEvent.keyDown(settings, { key: 'Enter' })
    // The page the item points at is open, not only the menu that is closed.
    expect(screen.getByTestId('location')).toHaveTextContent('/me/settings')
    expect(pick.close).toHaveBeenCalled()
    const reports = screen.getByTestId('user-menu-reports')
    reports.focus()
    fireEvent.keyDown(reports, { key: ' ' })
    expect(screen.getByTestId('location')).toHaveTextContent('/me/problem-reports')
    expect(pick.close).toHaveBeenCalledTimes(2)
  })

  it('Escape closes the menu and gives the focus back to the trigger, Tab closes it', () => {
    const { anchor, pick } = setup()
    const item = screen.getByTestId('user-menu-settings')
    item.focus()
    fireEvent.keyDown(item, { key: 'Escape' })
    expect(pick.close).toHaveBeenCalled()
    expect(anchor.current).toHaveFocus()
    fireEvent.keyDown(item, { key: 'Tab' })
    expect(pick.close).toHaveBeenCalledTimes(2)
  })

  it('a mousedown outside closes the menu', () => {
    const { pick } = setup()
    fireEvent.mouseDown(document.body)
    expect(pick.close).toHaveBeenCalled()
  })

  it('the trigger carries the name of the person and the aria attributes of a menu button', () => {
    const { triggerEl } = setup()
    const trigger = screen.getByTestId('user-menu-trigger')
    expect(trigger).toHaveAttribute('aria-haspopup', 'menu')
    expect(trigger).toHaveAttribute('aria-expanded', 'false')
    expect(trigger).toHaveAccessibleName('Account menu: Test User')
    expect(trigger).toHaveTextContent('Test User')
    expect(trigger.querySelector('svg')).toBeNull()
    expect(triggerEl.current).toBe(trigger)
  })

  it('the initials of a name: the first letter of the first word and of the second', () => {
    expect(userMenuInitials('Test User')).toBe('TU')
    expect(userMenuInitials('Test Person')).toBe('TP')
    expect(userMenuInitials('Cher')).toBe('C')
    expect(userMenuInitials('  ')).toBe('')
  })
})
