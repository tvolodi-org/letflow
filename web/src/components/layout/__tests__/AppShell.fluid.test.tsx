// @vitest-environment jsdom
import { afterEach, describe, expect, it, vi } from 'vitest'
import { render, screen, cleanup } from '@testing-library/react'
import { MemoryRouter, Route, Routes } from 'react-router-dom'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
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

async function renderAt(path: string) {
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
    <MemoryRouter initialEntries={[path]}>
      <BrandingProvider>
        <AccessStateProvider state={accessState('platformAdmin')}>
          <Routes>
            <Route element={<AppShell />}>
              <Route path="*" element={<div>page</div>} />
            </Route>
          </Routes>
        </AccessStateProvider>
      </BrandingProvider>
    </MemoryRouter>,
  )
}

// The first test pays the cold import of the whole AppShell, which passes the 5 s default on a loaded host.
describe('J3-8 AppShell fluid content for the data screens that opt in', { timeout: 30_000 }, () => {
  it('the movements journal fills wide windows', async () => {
    await renderAt('/admin/stock/movements')
    expect(screen.getByRole('main')).toHaveClass('lf-content--fluid')
  })

  it('T9 the items registry fills wide windows', async () => {
    await renderAt('/admin/catalog/items')
    expect(screen.getByRole('main')).toHaveClass('lf-content--fluid')
  })

  it('a sub-path of an opted-in screen is fluid too; other screens keep the capped column', async () => {
    await renderAt('/admin/stock/movements/x')
    expect(screen.getByRole('main')).toHaveClass('lf-content--fluid')
    cleanup()
    await renderAt('/instances')
    expect(screen.getByRole('main')).not.toHaveClass('lf-content--fluid')
    expect(screen.getByRole('main')).toHaveClass('lf-content')
  })

  it('F1 the Balances route fills wide windows', async () => {
    await renderAt('/admin/stock/balances')
    expect(screen.getByRole('main')).toHaveClass('lf-content--fluid')
  })

  it('T-2042 the asset cards list and its Photos tab fill wide windows (2560 px)', async () => {
    await renderAt('/admin/assets/cards')
    expect(screen.getByRole('main')).toHaveClass('lf-content--fluid')
  })

  it.each([
    '/admin/stock/documents/d1',
    '/admin/stock/counts/c1',
    '/admin/assets/documents/d1',
    '/admin/assets/counts/c1',
  ])('T-2020 the document screen %s uses the full width of a 2560 px window', async (path) => {
    await renderAt(path)
    expect(screen.getByRole('main')).toHaveClass('lf-content--fluid')
  })

  it('REQ-939 the employee screen fills the width of the window', async () => {
    await renderAt('/admin/hr/employees')
    expect(screen.getByRole('main')).toHaveClass('lf-content--fluid')
  })

  it('REQ-939 the card of an employee fills the width of the window too', async () => {
    await renderAt('/admin/hr/employees/2b7c1d34-5e6f-4a8b-9c0d-1e2f3a4b5c6d')
    expect(screen.getByRole('main')).toHaveClass('lf-content--fluid')
  })
})
