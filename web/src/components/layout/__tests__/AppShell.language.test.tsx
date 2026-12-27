// @vitest-environment jsdom
/** D-083: the switcher sits in the TopBar and the left menu follows it in en, ru, kk. */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import { render, screen, cleanup, within } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import { MemoryRouter, Route, Routes } from 'react-router-dom'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import type { UserSession } from '@/types/api'
import { useUiLocaleStore } from '@/i18n/uiLocaleStore'
import { navMessages } from '../navMessages'
import { mySettingsMessages } from '@/pages/me/mySettingsMessages'
import { myProblemReportsMessages } from '@/pages/me/myProblemReportsMessages'
import { UI_LOCALES } from '@/i18n/uiLocaleStore'
import { NAV_ITEMS } from '../AppShell'

expect.extend(jestDomMatchers)

vi.mock('@tanstack/react-query', () => ({ useQuery: vi.fn(() => ({ data: undefined })) }))
vi.mock('@/auth/AuthContext', () => ({ useAuth: vi.fn() }))
vi.mock('@/api/client', () => ({
  client: { get: vi.fn(() => Promise.resolve({ items: [] })) },
  resolveApiUrl: (path: string) => path,
}))

const SESSION: UserSession = {
  token: 'tok',
  display_name: 'Test User',
  loginSource: null,
  tenant_slug: 'acme',
  tenant_display_name: 'Acme Co',
  tenant_id: 'tid-acme',
  tenant_type: 'production',
}

beforeEach(() => {
  window.localStorage.clear()
  useUiLocaleStore.getState().setLocaleTransient('en')
})
afterEach(() => {
  cleanup()
  window.localStorage.clear()
  useUiLocaleStore.getState().reloadFromEnvironment()
})

async function renderShell(fixture: 'platformAdmin' | 'storekeeper' | 'tenantAdmin' = 'platformAdmin') {
  const { useAuth } = await import('@/auth/AuthContext')
  vi.mocked(useAuth).mockReturnValue({
    session: SESSION,
    isAuthenticated: true,
    isLoading: false,
    loginSource: null,
    login: vi.fn(),
    logout: vi.fn(),
    setSession: vi.fn(),
    switchTenant: vi.fn(),
    switchingToTenantSlug: null,
  })
  const { BrandingProvider } = await import('@/theming/BrandingProvider')
  const { AppShell } = await import('../AppShell')
  const { AccessStateProvider } = await import('@/auth/access/AccessContext')
  const { accessState } = await import('@/auth/access/fixtures')
  render(
    <MemoryRouter initialEntries={['/instances']}>
      <BrandingProvider>
        <AccessStateProvider state={accessState(fixture)}>
          <Routes>
            <Route element={<AppShell />}>
              <Route path="/instances" element={<div>page</div>} />
            </Route>
          </Routes>
        </AccessStateProvider>
      </BrandingProvider>
    </MemoryRouter>,
  )
}

describe('AppShell language switch', () => {
  it('T2012 uses plain process names and a branch icon in every language', async () => {
    await renderShell()
    const labels = { en: 'Business processes', ru: 'Бизнес-процессы', kk: 'Бизнес-процестер' }
    for (const locale of UI_LOCALES) {
      const { act } = await import('@testing-library/react')
      act(() => useUiLocaleStore.getState().setLocaleTransient(locale))
      const link = screen.getByRole('link', { name: labels[locale] })
      expect(link).toHaveAttribute('href', '/definitions')
      expect(link.querySelector('svg.lucide-git-branch')).not.toBeNull()
    }
  })
  // REQ-957: My settings and My reports left the top bar; they are the first two items of the menu of
  // the person, and the language switch left the top bar too: it is the third item of that menu.
  it('L7 has the My settings item in the menu of the person, named in the current language', async () => {
    await renderShell()
    await userEvent.click(screen.getByTestId('user-menu-trigger'))
    const link = screen.getByTestId('user-menu-settings')
    expect(link).toHaveAttribute('href', '/me/settings')
    expect(link).toHaveAccessibleName(mySettingsMessages.en.link)
    await userEvent.click(screen.getByTestId('user-menu-language-ru'))
    await userEvent.click(screen.getByTestId('user-menu-trigger'))
    expect(screen.getByTestId('user-menu-settings')).toHaveAccessibleName(mySettingsMessages.ru.link)
  })

  it('REQ-872 has the My reports item next to My settings, for a warehouse-only and a tenant-admin session', async () => {
    for (const fixture of ['storekeeper', 'tenantAdmin'] as const) {
      await renderShell(fixture)
      await userEvent.click(screen.getByTestId('user-menu-trigger'))
      const settings = screen.getByTestId('user-menu-settings')
      const link = screen.getByTestId('user-menu-reports')
      expect(link).toHaveAttribute('href', '/me/problem-reports')
      expect(link).toHaveAccessibleName(myProblemReportsMessages.en.link)
      expect(settings.nextElementSibling).toBe(link)
      await userEvent.click(screen.getByTestId('user-menu-language-ru'))
      await userEvent.click(screen.getByTestId('user-menu-trigger'))
      expect(screen.getByTestId('user-menu-reports')).toHaveAccessibleName(myProblemReportsMessages.ru.link)
      cleanup()
      useUiLocaleStore.getState().setLocaleTransient('en')
    }
  })

  it('has the language group of the menu of the person with the three languages', async () => {
    await renderShell()
    await userEvent.click(screen.getByTestId('user-menu-trigger'))
    const group = screen.getByTestId('user-menu-language')
    for (const name of ['English', 'Русский', 'Қазақша']) {
      expect(within(group).getByRole('menuitemradio', { name: new RegExp(name) })).toBeInTheDocument()
    }
  })

  it('choosing a language relabels the menu at once and persists', async () => {
    await renderShell()
    const nav = screen.getByRole('navigation', { name: 'Main' })
    expect(within(nav).getByText('My Tasks')).toBeInTheDocument()
    await userEvent.click(screen.getByTestId('user-menu-trigger'))
    await userEvent.click(screen.getByRole('menuitemradio', { name: /Русский/ }))
    expect(within(nav).getByText(navMessages.ru.items['/tasks'])).toBeInTheDocument()
    expect(within(nav).getByText(navMessages.ru.groups.work)).toBeInTheDocument()
    expect(window.localStorage.getItem('lf-locale')).toBe('ru')
    await userEvent.click(screen.getByTestId('user-menu-trigger'))
    await userEvent.click(screen.getByRole('menuitemradio', { name: /Қазақша/ }))
    expect(within(nav).getByText(navMessages.kk.items['/tasks'])).toBeInTheDocument()
    expect(window.localStorage.getItem('lf-locale')).toBe('kk')
  })

  it('the Sign out entry of the menu follows the language', async () => {
    await renderShell()
    await userEvent.click(screen.getByTestId('user-menu-trigger'))
    expect(screen.getByTestId('user-menu-sign-out')).toHaveTextContent('Sign out')
    await userEvent.click(screen.getByTestId('user-menu-language-ru'))
    await userEvent.click(screen.getByTestId('user-menu-trigger'))
    expect(screen.getByTestId('user-menu-sign-out')).toHaveTextContent('Выйти')
    await userEvent.click(screen.getByTestId('user-menu-language-kk'))
    await userEvent.click(screen.getByTestId('user-menu-trigger'))
    expect(screen.getByTestId('user-menu-sign-out')).toHaveTextContent('Шығу')
  })

  it('keyboard: arrows and Escape work in the language group of the menu', async () => {
    await renderShell()
    const user = userEvent.setup()
    const trigger = screen.getByTestId('user-menu-trigger')
    trigger.focus()
    // ArrowDown opens the menu on its first item (My settings); two more reach the language group.
    await user.keyboard('{ArrowDown}{ArrowDown}{ArrowDown}')
    expect(screen.getByRole('menuitemradio', { name: /English/ })).toHaveFocus()
    await user.keyboard('{Escape}')
    expect(trigger).toHaveFocus()
  })
})

describe('nav catalog', () => {
  it('L-4: module nav routes (locations, stock) have a word in en, ru and kk', () => {
    const routes = [
      '/admin/locations',
      '/admin/locations/links',
      '/admin/stock/documents',
      '/admin/stock/balances',
      '/admin/stock/movements',
      '/admin/stock/counts',
      '/admin/stock/low-stock',
    ]
    for (const l of UI_LOCALES) for (const to of routes) expect(navMessages[l].items[to], `${l} ${to}`).toBeTruthy()
    expect(navMessages.ru.items['/admin/stock/balances']).not.toBe(navMessages.en.items['/admin/stock/balances'])
    expect(navMessages.kk.items['/admin/stock/counts']).not.toBe(navMessages.en.items['/admin/stock/counts'])
  })

  it('every NAV_ITEMS route and group has a word in en, ru and kk', () => {
    for (const l of UI_LOCALES) {
      for (const n of NAV_ITEMS) expect(navMessages[l].items[n.to], `${l} ${n.to}`).toBeTruthy()
      expect(Object.values(navMessages[l].groups).every(Boolean)).toBe(true)
      // REQ-945: the five groups of the section Company administration have a word in every locale.
      for (const [key, word] of Object.entries(navMessages[l].adminGroups)) expect(word, `${l} ${key}`).toBeTruthy()
    }
    // The Kazakh word of a group is not the Russian word of the same group.
    for (const key of Object.keys(navMessages.en.adminGroups) as (keyof typeof navMessages.en.adminGroups)[]) {
      expect(navMessages.kk.adminGroups[key], `kk ${key}`).not.toBe(navMessages.ru.adminGroups[key])
    }
  })
})
