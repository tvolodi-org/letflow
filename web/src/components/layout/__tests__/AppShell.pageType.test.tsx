// @vitest-environment jsdom
/** T-5100: the page type is declared by the page (design rule 16), and the shell takes the width
 *  of its column from the declaration. T-5103: the declaration beats the default of the shell —
 *  a page that declares nothing is `data` (the wide column), and the list of the fluid paths that
 *  decided the width of an undeclared page is gone. */
import { afterEach, describe, expect, it, vi } from 'vitest'
import { render, screen, cleanup } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import { Link, MemoryRouter, Route, Routes } from 'react-router-dom'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import type { ReactNode } from 'react'
import type { UserSession } from '@/types/api'

expect.extend(jestDomMatchers)

vi.mock('@tanstack/react-query', () => ({
  useQuery: vi.fn(() => ({ data: undefined })),
}))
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

afterEach(cleanup)

async function renderShell(initialPath: string, routes: { path: string; element: ReactNode }[]) {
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
    <MemoryRouter initialEntries={[initialPath]}>
      <BrandingProvider>
        <AccessStateProvider state={accessState('platformAdmin')}>
          <Routes>
            <Route element={<AppShell />}>
              {routes.map((route) => (
                <Route key={route.path} path={route.path} element={route.element} />
              ))}
            </Route>
          </Routes>
        </AccessStateProvider>
      </BrandingProvider>
    </MemoryRouter>,
  )
}

async function renderAt(path: string, page: ReactNode) {
  await renderShell(path, [{ path: '*', element: page }])
}

const main = () => screen.getByRole('main')

// The first test pays the cold import of the whole AppShell, which passes the 5 s default on a loaded host.
describe('T-5100 the page type of a page sets the width of the column', { timeout: 30_000 }, () => {
  it('the declaration of the page beats the default of the shell', async () => {
    const { PageTypeDeclaration } = await import('../pageType')
    await renderAt('/admin/stock/movements', <PageTypeDeclaration type="form" />)
    expect(main()).toHaveClass('lf-content')
    expect(main()).not.toHaveClass('lf-content--fluid')
  })

  it('a page that declares `data` fills the window', async () => {
    const { PageTypeDeclaration } = await import('../pageType')
    await renderAt('/instances', <PageTypeDeclaration type="data" />)
    expect(main()).toHaveClass('lf-content--fluid')
  })

  it('a reading page gets the measure column', async () => {
    const { PageTypeDeclaration } = await import('../pageType')
    await renderAt('/instances', <PageTypeDeclaration type="reading" />)
    expect(main()).toHaveClass('lf-content--reading')
    expect(main()).toHaveClass('lf-content')
    expect(main()).not.toHaveClass('lf-content--fluid')
  })

  it('no declaration is data on every path', async () => {
    await renderAt('/admin/stock/movements', <div>page</div>)
    expect(main()).toHaveClass('lf-content--fluid')
    cleanup()
    await renderAt('/instances', <div>page</div>)
    expect(main()).toHaveClass('lf-content--fluid')
    expect(main()).not.toHaveClass('lf-content--reading')
  })

  it('a page header declares the type of its page', async () => {
    const { PageHeader } = await import('@/components/ui/PageHeader')
    await renderAt('/instances', <PageHeader title="Departments" pageType="form" />)
    expect(main()).toHaveClass('lf-content')
    expect(main()).not.toHaveClass('lf-content--fluid')
  })

  it('the declaration of the new page is not clobbered by the navigation', async () => {
    const { PageTypeDeclaration } = await import('../pageType')
    await renderShell('/instances', [
      { path: '/instances', element: <Link to="/admin/stock/movements">go</Link> },
      { path: '/admin/stock/movements', element: <PageTypeDeclaration type="form" /> },
    ])
    // The default of the shell: '/instances' declares nothing, so the column is the wide one.
    expect(main()).toHaveClass('lf-content--fluid')
    await userEvent.click(screen.getByRole('link', { name: 'go' }))
    // The page that is mounting declares `form`: the declaration wins over the default of the
    // shell, so the shell does not reset the value on the path change.
    expect(main()).toHaveClass('lf-content')
    expect(main()).not.toHaveClass('lf-content--fluid')
  })

  it('the declaration of the page that is left does not leak into the next one', async () => {
    const { PageTypeDeclaration } = await import('../pageType')
    await renderShell('/instances', [
      {
        path: '/instances',
        element: (
          <>
            <PageTypeDeclaration type="reading" />
            <Link to="/admin/stock/movements">go</Link>
          </>
        ),
      },
      { path: '/admin/stock/movements', element: <div>plain page</div> },
    ])
    expect(main()).toHaveClass('lf-content--reading')
    await userEvent.click(screen.getByRole('link', { name: 'go' }))
    // The default of the shell takes over again: a page that declares nothing is `data`.
    expect(main()).toHaveClass('lf-content--fluid')
    expect(main()).not.toHaveClass('lf-content--reading')
  })
})
