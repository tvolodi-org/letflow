// @vitest-environment jsdom
/** REQ-957 — the menu of the person in the shell: the trigger of the top bar, the header of the menu,
 *  the six items and what leaves the top bar and the footer. The shell is rendered here as it is in
 *  AppShell.sidenav.test.tsx. */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import { render, screen, cleanup, act, within } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import { MemoryRouter, Route, Routes } from 'react-router-dom'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { navMessages } from '../navMessages'
import { mySettingsMessages } from '@/pages/me/mySettingsMessages'
import { myProblemReportsMessages } from '@/pages/me/myProblemReportsMessages'
import { themeToggleMessages } from '@/components/ui/ThemeToggle'
import { GLOSSARY } from '@/i18n/glossary'
import { useUiLocaleStore } from '@/i18n/uiLocaleStore'

expect.extend(jestDomMatchers)

vi.mock('@tanstack/react-query', () => ({ useQuery: vi.fn(() => ({ data: undefined })) }))
vi.mock('@/auth/AuthContext', () => ({ useAuth: vi.fn() }))
vi.mock('@/auth/OidcManager', () => ({
  getOidcManager: vi.fn(async () => ({ signinRedirect: vi.fn() })),
  oidcManager: { signinSilentCallback: vi.fn() },
}))
vi.mock('@/api/client', () => ({
  client: { get: vi.fn(() => Promise.resolve({ items: [] })) },
  resolveApiUrl: (path: string) => path,
}))

beforeEach(async () => {
  localStorage.clear()
  document.documentElement.removeAttribute('data-theme')
  const { resetDefaultLayoutStore } = await import('@/hooks/useLayoutPrefs')
  resetDefaultLayoutStore()
  useUiLocaleStore.getState().setLocale('en')
})
afterEach(async () => {
  cleanup()
  const { useUiLocaleStore: store } = await import('@/i18n/uiLocaleStore')
  act(() => store.getState().setLocale('en'))
})

type Session = {
  display_name: string
  tenant_display_name?: string | null
}

async function renderShell(over: { session?: Session; fixture?: 'platformAdmin' | 'storekeeper' | 'tenantAdmin'; roles?: string[] | null } = {}) {
  const { useAuth } = await import('@/auth/AuthContext')
  const logout = vi.fn()
  vi.mocked(useAuth).mockReturnValue({
    session: {
      token: 't',
      display_name: over.session?.display_name ?? 'Test User',
      loginSource: null,
      tenant_slug: 'acme',
      tenant_display_name: over.session?.tenant_display_name === undefined ? 'Acme Co' : over.session.tenant_display_name,
      tenant_id: 'tid',
      tenant_type: 'production',
    },
    isAuthenticated: true,
    isLoading: false,
    loginSource: null,
    login: vi.fn(),
    logout,
    setSession: vi.fn(),
    switchTenant: vi.fn(),
    switchingToTenantSlug: null,
  })
  const { BrandingProvider } = await import('@/theming/BrandingProvider')
  const { AppShell } = await import('../AppShell')
  const { AccessStateProvider } = await import('@/auth/access/AccessContext')
  const { accessState, ACCESS_FIXTURES } = await import('@/auth/access/fixtures')
  const state =
    over.roles == null
      ? accessState(over.fixture ?? 'platformAdmin')
      : { status: 'ready' as const, info: { ...ACCESS_FIXTURES.tenantAdmin, roles: over.roles } }
  const result = render(
    <MemoryRouter initialEntries={['/instances']}>
      <BrandingProvider>
        <AccessStateProvider state={state}>
          <Routes>
            <Route element={<AppShell />}>
              <Route path="/instances" element={<p>Instances page</p>} />
              <Route path="/me/settings" element={<p>My settings page</p>} />
              <Route path="/me/problem-reports" element={<p>My reports page</p>} />
            </Route>
          </Routes>
        </AccessStateProvider>
      </BrandingProvider>
    </MemoryRouter>,
  )
  return { ...result, logout }
}

const openMenu = async () => {
  await userEvent.click(await screen.findByTestId('user-menu-trigger'))
}

const drawnItems = () =>
  Array.from(document.querySelectorAll<HTMLElement>('[role="menuitem"], [role="menuitemradio"]')).map((el) =>
    el.getAttribute('data-testid'),
  )

describe('REQ-957 the menu of the person', { timeout: 30_000 }, () => {
  it('1 the trigger is the last control of the end slot of the top bar and carries the name of the person', async () => {
    await renderShell()
    const bar = await screen.findByTestId('topbar')
    const trigger = within(bar).getByTestId('user-menu-trigger')
    expect(trigger).toHaveAttribute('aria-haspopup', 'menu')
    expect(trigger).toHaveAttribute('aria-expanded', 'false')
    expect(trigger).toHaveAccessibleName('Account menu: Test User')
    expect(trigger).toHaveTextContent('Test User')
    // Never an icon-only button: no icon of its own and the text is never empty.
    expect(trigger.querySelector('svg')).toBeNull()
    expect(trigger.textContent?.trim()).not.toBe('')
    // The last control of the end slot.
    const end = bar.querySelector('.lf-topbar__end') as HTMLElement
    expect(end.lastElementChild).toBe(trigger)
    await userEvent.click(trigger)
    expect(trigger).toHaveAttribute('aria-expanded', 'true')
  })

  it('2 the header names the person, the role and the organisation', async () => {
    await renderShell({ fixture: 'tenantAdmin' })
    await openMenu()
    expect(screen.getByTestId('user-menu-header')).toBeInTheDocument()
    expect(screen.getByTestId('user-menu-name')).toHaveTextContent('Test User')
    expect(screen.getByTestId('user-menu-roles')).toHaveTextContent('Role: Organisation administrator')
    expect(screen.getByTestId('user-menu-organisation')).toHaveTextContent('Organisation: Acme Co')
    // The header is not a menu item.
    expect(screen.getByTestId('user-menu-header').getAttribute('role')).toBeNull()
  })

  it('2b a session with no name for the organisation has no organisation line', async () => {
    await renderShell({ session: { display_name: 'Test User', tenant_display_name: null } })
    await openMenu()
    expect(screen.getByTestId('user-menu-header')).toBeInTheDocument()
    expect(screen.queryByTestId('user-menu-organisation')).toBeNull()
  })

  it('2c a caller with no role has no role line at all', async () => {
    await renderShell({ roles: [] })
    await openMenu()
    expect(screen.getByTestId('user-menu-header')).toBeInTheDocument()
    expect(screen.queryByTestId('user-menu-roles')).toBeNull()
    expect(screen.getByTestId('user-menu-organisation')).toHaveTextContent('Organisation: Acme Co')
  })

  it('3 the item My settings goes to the route of the screen of today', async () => {
    await renderShell()
    await openMenu()
    const item = screen.getByTestId('user-menu-settings')
    expect(item).toHaveAttribute('href', '/me/settings')
    expect(item).toHaveTextContent(mySettingsMessages.en.link)
    expect(item).toHaveAttribute('role', 'menuitem')
  })

  it('4 the item My reports goes to the route of the screen of today', async () => {
    await renderShell()
    await openMenu()
    const item = screen.getByTestId('user-menu-reports')
    expect(item).toHaveAttribute('href', '/me/problem-reports')
    expect(item).toHaveTextContent(myProblemReportsMessages.en.link)
  })

  it('5 the item Language is a group of three radio items, the current one carries the check', async () => {
    await renderShell()
    await openMenu()
    const group = screen.getByTestId('user-menu-language')
    expect(group).toHaveTextContent('Language')
    for (const code of ['en', 'ru', 'kk']) {
      expect(screen.getByTestId(`user-menu-language-${code}`)).toHaveAttribute('role', 'menuitemradio')
    }
    expect(screen.getByTestId('user-menu-language-en')).toHaveAttribute('aria-checked', 'true')
    expect(screen.getByTestId('user-menu-language-ru')).toHaveAttribute('aria-checked', 'false')
  })

  it('5b choosing a language applies it at once, saves it under lf-locale and gives the focus back to the trigger', async () => {
    await renderShell()
    const trigger = await screen.findByTestId('user-menu-trigger')
    await openMenu()
    await userEvent.click(screen.getByTestId('user-menu-language-ru'))
    expect(window.localStorage.getItem('lf-locale')).toBe('ru')
    // The shell relabels at once.
    expect(await screen.findByRole('link', { name: 'Мои задачи' })).toBeInTheDocument()
    // The menu closed and the focus went back to the trigger.
    expect(screen.queryByTestId('user-menu')).toBeNull()
    expect(trigger).toHaveFocus()
  })

  it('6 the item Theme is a group of two radio items, the current one carries the check', async () => {
    await renderShell()
    await openMenu()
    const group = screen.getByTestId('user-menu-theme')
    expect(group).toHaveTextContent('Theme')
    expect(screen.getByTestId('user-menu-theme-light')).toHaveAttribute('role', 'menuitemradio')
    expect(screen.getByTestId('user-menu-theme-dark')).toHaveAttribute('role', 'menuitemradio')
    expect(screen.getByTestId('user-menu-theme-light')).toHaveAttribute('aria-checked', 'true')
  })

  it('6b choosing the dark theme applies it at once and saves it under lf-theme', async () => {
    await renderShell()
    await openMenu()
    await userEvent.click(screen.getByTestId('user-menu-theme-dark'))
    expect(document.documentElement.getAttribute('data-theme')).toBe('dark')
    expect(window.localStorage.getItem('lf-theme')).toBe('dark')
    expect(screen.queryByTestId('user-menu')).toBeNull()
  })

  it('7 the item Reset layout forgets every saved size and asks for no confirmation', async () => {
    localStorage.setItem(
      'lf.prefs.ui.layout.v1.anon',
      JSON.stringify({ v: 1, shell: { sidenav: { collapsed: true } }, screens: { s: { collapsed: { list: [0] } } } }),
    )
    const { resetDefaultLayoutStore } = await import('@/hooks/useLayoutPrefs')
    resetDefaultLayoutStore()
    await renderShell()
    await openMenu()
    const item = screen.getByTestId('user-menu-reset-layout')
    expect(item).toHaveAttribute('title', 'Forget every saved panel size, collapsed panel and column width')
    await userEvent.click(item)
    expect(localStorage.getItem('lf.prefs.ui.layout.v1.anon')).toBeNull()
  })

  it('8 the item Sign out logs the session out, and a separator stands before it', async () => {
    const { logout } = await renderShell()
    await openMenu()
    const signOut = screen.getByTestId('user-menu-sign-out')
    expect(signOut).toHaveTextContent(navMessages.en.signOut)
    const sep = document.querySelector('.lf-formmenu__sep')
    expect(sep).not.toBeNull()
    expect(sep?.getAttribute('role')).toBe('separator')
    expect(signOut.compareDocumentPosition(sep as Node) & Node.DOCUMENT_POSITION_PRECEDING).toBeTruthy()
    await userEvent.click(signOut)
    expect(logout).toHaveBeenCalledTimes(1)
  })

  it('9 the six items are drawn in their order, the groups in their place', async () => {
    await renderShell()
    await openMenu()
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

  it('10 My reports, My settings and the language switch leave the top bar; the bell and Report a problem stay', async () => {
    await renderShell()
    const bar = await screen.findByTestId('topbar')
    const end = bar.querySelector('.lf-topbar__end') as HTMLElement
    // The end slot holds exactly three controls: Report a problem, the bell and the trigger of the
    // menu. My reports, My settings and the language switch are no longer among them.
    expect(end.children).toHaveLength(3)
    expect(Array.from(end.children).map((el) => el.getAttribute('data-testid'))).toEqual([
      'topbar-report-problem',
      'notification-bell',
      'user-menu-trigger',
    ])
    expect(within(bar).queryByTestId('language-switcher-trigger')).toBeNull()
    // The top bar ends with the trigger of the menu.
    expect(end.lastElementChild).toBe(within(bar).getByTestId('user-menu-trigger'))
    // The two screens are in the menu now.
    await openMenu()
    expect(screen.getByTestId('user-menu-settings')).toBeInTheDocument()
    expect(screen.getByTestId('user-menu-reports')).toBeInTheDocument()
  })

  it('11 the footer of the expanded rail holds the display name and nothing else', async () => {
    await renderShell()
    const foot = (await screen.findByTestId('user-display-name')).closest('.lf-sidenav__foot') as HTMLElement
    expect(foot).not.toBeNull()
    expect(within(foot).getByTestId('user-display-name')).toBeInTheDocument()
    // Nothing else: no button (Sign out, Reset layout, the theme switch) and no second line (the role
    // line, which is the line of the header of the menu of the person).
    expect(foot.children).toHaveLength(1)
    expect(foot.firstElementChild).toBe(screen.getByTestId('user-display-name'))
    expect(foot.querySelectorAll('button')).toHaveLength(0)
  })

  it('12 the collapsed rail holds exactly one button: the avatar with the initials, and it opens the same menu', async () => {
    const { container } = await renderShell()
    const app = container.querySelector('.lf-app') as HTMLElement
    await userEvent.click(screen.getByTestId('sidenav-toggle'))
    expect(app).toHaveAttribute('data-nav', 'collapsed')
    const foot = (await screen.findByTestId('sidenav')).querySelector('.lf-sidenav__foot') as HTMLElement
    expect(foot.querySelectorAll('button')).toHaveLength(1)
    const rail = within(foot).getByTestId('user-menu-rail-trigger')
    expect(rail).toHaveTextContent('TU')
    expect(rail).toHaveAccessibleName('Account menu: Test User')
    expect(rail).toHaveAttribute('aria-haspopup', 'menu')
    expect(rail).toHaveAttribute('aria-expanded', 'false')
    await userEvent.click(rail)
    expect(rail).toHaveAttribute('aria-expanded', 'true')
    // The same menu, the same items, the same header.
    expect(screen.getByTestId('user-menu-header')).toBeInTheDocument()
    expect(drawnItems()[0]).toBe('user-menu-settings')
  })

  it('13 the menu is a list of full-width items on a phone: the classes of the items and of the menu', async () => {
    await renderShell()
    await openMenu()
    expect(screen.getByTestId('user-menu')).toHaveClass('lf-usermenu')
    for (const id of ['user-menu-settings', 'user-menu-reports', 'user-menu-language-en', 'user-menu-theme-light', 'user-menu-reset-layout', 'user-menu-sign-out']) {
      expect(screen.getByTestId(id), id).toHaveClass('lf-usermenu__item')
    }
  })

  it('14 the keys of the menu of the product: arrows, Home, End, Enter, Space, Escape, Tab and a click outside', async () => {
    const user = userEvent.setup()
    await renderShell()
    const trigger = await screen.findByTestId('user-menu-trigger')
    trigger.focus()
    await user.keyboard('{ArrowDown}')
    expect(screen.getByTestId('user-menu-settings')).toHaveFocus()
    await user.keyboard('{ArrowDown}')
    expect(screen.getByTestId('user-menu-reports')).toHaveFocus()
    await user.keyboard('{End}')
    expect(screen.getByTestId('user-menu-sign-out')).toHaveFocus()
    await user.keyboard('{Home}')
    expect(screen.getByTestId('user-menu-settings')).toHaveFocus()
    await user.keyboard('{Escape}')
    expect(screen.queryByTestId('user-menu')).toBeNull()
    expect(trigger).toHaveFocus()
    // A click outside closes it.
    await user.click(trigger)
    expect(screen.getByTestId('user-menu')).toBeInTheDocument()
    await user.click(document.body)
    expect(screen.queryByTestId('user-menu')).toBeNull()
  })

  it('14b the menu opened with a click closes with Escape while the focus is on the trigger', async () => {
    const user = userEvent.setup()
    await renderShell()
    const trigger = await screen.findByTestId('user-menu-trigger')
    await user.click(trigger)
    expect(screen.getByTestId('user-menu')).toBeInTheDocument()
    // A click does not move the focus into the menu: the focus is still on the trigger, and the menu
    // is drawn in the portal, so the trigger itself has to answer the keys that close it.
    expect(trigger).toHaveFocus()
    await user.keyboard('{Escape}')
    expect(screen.queryByTestId('user-menu')).toBeNull()
    expect(trigger).toHaveFocus()
    // Tab closes it too.
    await user.click(trigger)
    expect(screen.getByTestId('user-menu')).toBeInTheDocument()
    await user.keyboard('{Tab}')
    expect(screen.queryByTestId('user-menu')).toBeNull()
  })

  it('14c the keyboard opens the page of a link item of the menu', async () => {
    const user = userEvent.setup()
    await renderShell()
    const trigger = await screen.findByTestId('user-menu-trigger')
    trigger.focus()
    await user.keyboard('{ArrowDown}')
    expect(screen.getByTestId('user-menu-settings')).toHaveFocus()
    await user.keyboard('{Enter}')
    // The page the item points at is open, not only the menu that is closed.
    expect(await screen.findByText('My settings page')).toBeInTheDocument()
  })

  it('15 every signed-in person sees the six items, whatever the role is', async () => {
    for (const fixture of ['tenantAdmin', 'storekeeper'] as const) {
      await renderShell({ fixture })
      await openMenu()
      expect(drawnItems()).toHaveLength(9)
      cleanup()
    }
  })

  it('15b the header names the built-in role in the language of the reader, a routing role as it is', async () => {
    await renderShell({ fixture: 'storekeeper' })
    await openMenu()
    expect(screen.getByTestId('user-menu-roles')).toHaveTextContent('Storekeeper')
    cleanup()
    await renderShell({ roles: ['CUSTOM_ROLE'] })
    await openMenu()
    expect(screen.getByTestId('user-menu-roles')).toHaveTextContent('CUSTOM_ROLE')
  })

  it('15c the public and the login pages have no menu at all', async () => {
    const { useAuth } = await import('@/auth/AuthContext')
    vi.mocked(useAuth).mockReturnValue({
      session: null,
      isAuthenticated: false,
      isLoading: false,
      loginSource: null,
      login: vi.fn(),
      logout: vi.fn(),
      setSession: vi.fn(),
      switchTenant: vi.fn(),
      switchingToTenantSlug: null,
    })
    const { ProtectedRoute } = await import('@/auth/ProtectedRoute')
    const { AppShell } = await import('../AppShell')
    const { BrandingProvider } = await import('@/theming/BrandingProvider')
    const { AccessStateProvider } = await import('@/auth/access/AccessContext')
    const { accessState } = await import('@/auth/access/fixtures')
    render(
      <MemoryRouter initialEntries={['/instances']}>
        <BrandingProvider>
          <AccessStateProvider state={accessState('platformAdmin')}>
            <ProtectedRoute>
              <AppShell />
            </ProtectedRoute>
          </AccessStateProvider>
        </BrandingProvider>
      </MemoryRouter>,
    )
    expect(screen.queryByTestId('user-menu-trigger')).toBeNull()
  })

  it('16 every new word exists in en, ru and kk, and the Kazakh text is neither the Russian nor the English one', async () => {
    const shellWords = ['accountMenu', 'organisation'] as const
    for (const key of shellWords) {
      const en = navMessages.en[key]
      const ru = navMessages.ru[key]
      const kk = navMessages.kk[key]
      expect(en, key).toBeTruthy()
      expect(ru, key).toBeTruthy()
      expect(kk, key).toBeTruthy()
      expect(kk, key).not.toBe(ru)
      expect(kk, key).not.toBe(en)
    }
    for (const key of ['group', 'lightTheme', 'darkTheme'] as const) {
      const en = themeToggleMessages.en[key]
      const ru = themeToggleMessages.ru[key]
      const kk = themeToggleMessages.kk[key]
      expect(en, key).toBeTruthy()
      expect(ru, key).toBeTruthy()
      expect(kk, key).toBeTruthy()
      expect(kk, key).not.toBe(ru)
      expect(kk, key).not.toBe(en)
    }
    // The words that exist are reused, not retyped.
    expect(navMessages.en.signOut).toBe('Sign out')
    expect(mySettingsMessages.en.link).toBe('My settings')
    expect(myProblemReportsMessages.en.link).toBe('My reports')
    expect(GLOSSARY['admin.role'].en).toBe('Role')
  })
})
