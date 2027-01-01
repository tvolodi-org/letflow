// @vitest-environment jsdom
/** T-1442 N1-N6 — collapsible side nav: toggle, labels in en/ru/kk, icons + title, remembered state, splitter, clamp. */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import { render, screen, cleanup, act, within } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import { MemoryRouter, Route, Routes } from 'react-router-dom'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'

expect.extend(jestDomMatchers)

vi.mock('@tanstack/react-query', () => ({ useQuery: vi.fn(() => ({ data: undefined })) }))
vi.mock('@/auth/AuthContext', () => ({ useAuth: vi.fn() }))
vi.mock('@/api/client', () => ({
  client: { get: vi.fn(() => Promise.resolve({ items: [] })) },
  resolveApiUrl: (path: string) => path,
}))

beforeEach(async () => {
  localStorage.clear()
  const { resetDefaultLayoutStore } = await import('@/hooks/useLayoutPrefs')
  resetDefaultLayoutStore()
})
afterEach(async () => {
  cleanup()
  const { useUiLocaleStore } = await import('@/i18n/uiLocaleStore')
  act(() => useUiLocaleStore.getState().setLocale('en'))
})

async function renderShell() {
  const { useAuth } = await import('@/auth/AuthContext')
  vi.mocked(useAuth).mockReturnValue({
    session: { token: 't', display_name: 'Test User', loginSource: null, tenant_slug: 'acme', tenant_display_name: 'Acme Co', tenant_id: 'tid', tenant_type: 'production' },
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
  return render(
    <MemoryRouter initialEntries={['/instances']}>
      <BrandingProvider>
        <AccessStateProvider state={accessState('platformAdmin')}>
          <Routes>
            <Route element={<AppShell />}>
              <Route path="/instances" element={<p>Instances page</p>} />
            </Route>
          </Routes>
        </AccessStateProvider>
      </BrandingProvider>
    </MemoryRouter>,
  )
}
const app = (c: HTMLElement) => c.querySelector('.lf-app') as HTMLElement

// The first test pays the cold import of the whole AppShell, which passes the 5 s default on a loaded host.
describe('AppShell side nav', { timeout: 30_000 }, () => {
  it('N1 the toggle collapses and expands the nav and flips aria-expanded and its label', async () => {
    const user = userEvent.setup()
    const { container } = await renderShell()
    expect(app(container)).toHaveAttribute('data-nav', 'expanded')
    const toggle = await screen.findByTestId('sidenav-toggle')
    expect(toggle).toHaveAttribute('aria-expanded', 'true')
    expect(toggle).toHaveAttribute('aria-label', 'Collapse the side nav')
    await user.click(toggle)
    expect(app(container)).toHaveAttribute('data-nav', 'collapsed')
    expect(toggle).toHaveAttribute('aria-expanded', 'false')
    expect(toggle).toHaveAttribute('aria-label', 'Expand the side nav')
    await user.click(toggle)
    expect(app(container)).toHaveAttribute('data-nav', 'expanded')
  })

  it('N1b R3.1 the toggle is once, at the right end of the company-name row in the pinned header, above the search and the first link', async () => {
    await renderShell()
    const toggle = await screen.findByTestId('sidenav-toggle')
    const head = screen.getByTestId('sidenav-head')
    expect(screen.getByTestId('sidenav').firstElementChild).toBe(head)
    expect(head.firstElementChild).toHaveClass('lf-sidenav__brand')
    expect(head.lastElementChild).toBe(toggle)
    expect(screen.getAllByTestId('sidenav-toggle')).toHaveLength(1)
    const follows = (el: Element) => !!(toggle.compareDocumentPosition(el) & Node.DOCUMENT_POSITION_FOLLOWING)
    expect(follows(screen.getByTestId('nav-search-input'))).toBe(true)
    expect(follows(screen.getAllByRole('link', { name: 'Running processes' })[0]!)).toBe(true)
    expect(toggle.closest('nav')).toBeNull()
    expect(toggle.closest('.lf-sidenav__foot')).toBeNull()
  })

  it('N1c R3.2 the toggle is the icon alone, with the same words as its name and tooltip', async () => {
    await renderShell()
    const toggle = await screen.findByTestId('sidenav-toggle')
    expect(toggle).toHaveTextContent('')
    expect(toggle.querySelector('svg')).toHaveAttribute('aria-hidden', 'true')
    expect(toggle).toHaveAttribute('title', 'Collapse the side nav')
  })

  it('N4c R3.3 the collapsed state is restored from the server value that arrives after the first paint', async () => {
    const { container } = await renderShell()
    expect(app(container)).toHaveAttribute('data-nav', 'expanded')
    const { useLayoutPrefs } = await import('@/hooks/useLayoutPrefs')
    let store: ReturnType<typeof useLayoutPrefs> | undefined
    function Probe() {
      store = useLayoutPrefs()
      return null
    }
    render(<Probe />)
    act(() => void store!.adoptServer({ v: 1, shell: { sidenav: { collapsed: true } }, screens: {} }))
    expect(app(container)).toHaveAttribute('data-nav', 'collapsed')
    expect(screen.getByTestId('sidenav-toggle')).toHaveAttribute('aria-expanded', 'false')
  })

  it('N4d R3.5 the name alone stays in the footer (REQ-957: the personal actions of the shell moved into the menu of the person)', async () => {
    await renderShell()
    const foot = (await screen.findByTestId('user-display-name')).closest('.lf-sidenav__foot')
    expect(foot).not.toBeNull()
    // The footer holds the display name and nothing else: no button (Sign out, Reset layout, the theme
    // switch) and no second line (the role line, which is the line of the header of the menu of the person).
    expect(foot!.children).toHaveLength(1)
    expect(foot!.firstElementChild).toBe(screen.getByTestId('user-display-name'))
    expect(foot!.querySelectorAll('button')).toHaveLength(0)
    expect(within(foot as HTMLElement).getByTestId('user-display-name')).toBeInTheDocument()
  })

  describe('under 900 px', () => {
    afterEach(() => vi.unstubAllGlobals())
    const phone = () =>
      vi.stubGlobal('matchMedia', (media: string) => ({
        matches: media === '(max-width: 900px)',
        media,
        addEventListener: () => {},
        removeEventListener: () => {},
        addListener: () => {},
        removeListener: () => {},
      }))

    it.each([
      ['en', 'Close menu'],
      ['ru', 'Закрыть меню'],
      ['kk', 'Мәзірді жабу'],
    ] as const)('N7 %s: the header holds "%s" instead of the collapse button', async (locale, words) => {
      phone()
      const { useUiLocaleStore } = await import('@/i18n/uiLocaleStore')
      act(() => useUiLocaleStore.getState().setLocale(locale))
      await renderShell()
      const close = await screen.findByTestId('sidenav-close')
      expect(screen.getByTestId('sidenav-head').lastElementChild).toBe(close)
      expect(close).toHaveAttribute('aria-label', words)
      expect(close).toHaveAttribute('title', words)
      expect(screen.queryByTestId('sidenav-toggle')).toBeNull()
    })

    it('N7b Close menu closes the open drawer and gives the focus back to the menu button', async () => {
      phone()
      const user = userEvent.setup()
      const { container } = await renderShell()
      const open = await screen.findByTestId('topbar-menu')
      await user.click(open)
      expect(app(container)).toHaveClass('is-nav-open')
      await user.click(screen.getByTestId('sidenav-close'))
      expect(app(container)).not.toHaveClass('is-nav-open')
      expect(open).toHaveFocus()
    })

    it('N7c a collapsed state saved on a desktop does not affect the drawer', async () => {
      phone()
      localStorage.setItem('lf.prefs.ui.layout.v1.anon', JSON.stringify({ v: 1, shell: { sidenav: { collapsed: true } }, screens: {} }))
      const { resetDefaultLayoutStore } = await import('@/hooks/useLayoutPrefs')
      resetDefaultLayoutStore()
      const { container } = await renderShell()
      expect(app(container)).toHaveAttribute('data-nav', 'expanded')
    })
  })

  it('N2 the toggle label is translated (ru, kk)', async () => {
    const { useUiLocaleStore } = await import('@/i18n/uiLocaleStore')
    act(() => useUiLocaleStore.getState().setLocale('ru'))
    await renderShell()
    expect(await screen.findByTestId('sidenav-toggle')).toHaveAttribute('aria-label', 'Свернуть меню')
    cleanup()
    act(() => useUiLocaleStore.getState().setLocale('kk'))
    await renderShell()
    expect(await screen.findByTestId('sidenav-toggle')).toHaveAttribute('aria-label', 'Мәзірді жию')
  })

  it('N3 every nav link keeps its accessible name, gets a title and an aria-hidden icon', async () => {
    await renderShell()
    const link = await screen.findByRole('link', { name: 'Running processes' })
    expect(link).toHaveAttribute('title', 'Running processes')
    const icon = link.querySelector('svg')
    expect(icon).toHaveAttribute('aria-hidden', 'true')
    expect(link.querySelector('span')?.textContent).toBe('Running processes')
  })

  it('N4 the collapsed state is restored from the stored layout', async () => {
    localStorage.setItem('lf.prefs.ui.layout.v1.anon', JSON.stringify({ v: 1, shell: { sidenav: { collapsed: true } }, screens: {} }))
    const { resetDefaultLayoutStore } = await import('@/hooks/useLayoutPrefs')
    resetDefaultLayoutStore()
    const { container } = await renderShell()
    expect(app(container)).toHaveAttribute('data-nav', 'collapsed')
    expect(await screen.findByTestId('sidenav-toggle')).toHaveAttribute('aria-expanded', 'false')
  })

  it('N4b collapsed: the rail carries the avatar button of the menu of the person (REQ-957)', async () => {
    const { container } = await renderShell()
    await userEvent.click(screen.getByTestId('sidenav-toggle'))
    expect(app(container)).toHaveAttribute('data-nav', 'collapsed')
    const foot = (await screen.findByTestId('sidenav')).querySelector('.lf-sidenav__foot') as HTMLElement
    const rail = within(foot).getByTestId('user-menu-rail-trigger')
    expect(rail).toHaveTextContent('TU')
    expect(rail).toHaveAccessibleName('Account menu: Test User')
    expect(foot.querySelectorAll('button')).toHaveLength(1)
  })

  it('N5the splitter on the nav edge is a separator with the 200-360 px range and the translated label', async () => {
    const { container } = await renderShell()
    await screen.findByTestId('sidenav')
    const h = container.querySelector('.lf-splitter') as HTMLElement
    expect(h).toBeTruthy()
    expect(h).toHaveAttribute('role', 'separator')
    expect(h).toHaveAttribute('aria-label', 'Resize the side nav')
    expect(h).toHaveAttribute('aria-controls', 'app-sidenav')
    expect(h.querySelector('.lf-splitter__btn')).toBeTruthy()
  })

  it('N6 a stored width outside 200-360 is clamped when applied and left as stored', async () => {
    localStorage.setItem('lf.prefs.ui.layout.v1.anon', JSON.stringify({ v: 1, shell: { sidenav: { w: 420 } }, screens: {} }))
    const { resetDefaultLayoutStore, useLayoutPrefs } = await import('@/hooks/useLayoutPrefs')
    resetDefaultLayoutStore()
    const { container } = await renderShell()
    expect(app(container).style.getPropertyValue('--sidenav-width')).toBe('360px')
    let w: number | undefined
    function Probe() {
      w = useLayoutPrefs().getShell().w
      return null
    }
    render(<Probe />)
    expect(w).toBe(420)
  })

  it('T5 the Reset layout entry of the menu of the person clears the stored layout (REQ-957)', async () => {
    localStorage.setItem('lf.prefs.ui.layout.v1.anon', JSON.stringify({ v: 1, shell: { sidenav: { collapsed: true } }, screens: { s: { collapsed: { list: [0] } } } }))
    const { resetDefaultLayoutStore } = await import('@/hooks/useLayoutPrefs')
    resetDefaultLayoutStore()
    const { container } = await renderShell()
    expect(app(container)).toHaveAttribute('data-nav', 'collapsed')
    await userEvent.click(await screen.findByTestId('user-menu-trigger'))
    const btn = await screen.findByTestId('user-menu-reset-layout')
    expect(btn).toHaveAttribute('title')
    act(() => void btn.click())
    expect(localStorage.getItem('lf.prefs.ui.layout.v1.anon')).toBeNull()
    expect(app(container)).not.toHaveAttribute('data-nav', 'collapsed')
  })

  it('N8 a module entry with no icon mapping gets a letter glyph', async () => {
    const { NavIcon } = await import('../navIcons')
    const { container } = render(<NavIcon to="/x/unknown" label="warehouse" />)
    expect(container.querySelector('[data-testid=nav-glyph]')?.textContent).toBe('W')
  })
})
