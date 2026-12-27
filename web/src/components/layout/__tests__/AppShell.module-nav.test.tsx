// @vitest-environment jsdom
/**
 * ISS-0836: the 'sample' module was removed from production REGISTERED_MODULES;
 * its test fixture data is kept here as a local const (moved to test-only data
 * per ISS-0836's acceptance criteria). The registry module is mocked so tests
 * do not depend on the production module list.
 */
import { afterEach, describe, expect, it, vi } from 'vitest'
import { render, screen, cleanup, fireEvent, waitFor } from '@testing-library/react'
import { MemoryRouter } from 'react-router-dom'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import type { UserSession } from '@/types/api'
import type { AccessFixtureName } from '@/auth/access/fixtures'
import type { InstalledModule } from '@/api/me'

expect.extend(jestDomMatchers)

// Test-only fixture module definition (was previously in production REGISTERED_MODULES;
// removed from registry.ts by ISS-0836, kept here as test-only data).
// T-4711: a module's items come from the server's menu answer (the `:menu` of its manifest), so the fixture answers it.
const word = (t: string) => ({ en: t, ru: t, kk: t })
const SAMPLE_MENU = {
  modules: ['sample'],
  groups: [],
  items: [{ key: 'sample.sample', module: 'sample', order: 10, route: '/sample', permission: 'ExamSessionStart', label: word('Sample') }],
}

vi.mock('@/modules/registry', () => ({
  getImportTypesFor: vi.fn((installed: InstalledModule[], can: (p: string) => boolean) =>
    installed.some((m) => m.module_id === 'sample')
      ? [{ entityType: 'sample_thing', permission: 'ExamSessionStart', labels: { en: 'Things', ru: 'Things', kk: 'Things' } }].filter((t) => can(t.permission))
      : [],
  ),
  REGISTERED_MODULE_ROUTE_OBJECTS: [],
  // T-4676: the menu catalogue merges in the words the registered modules declare; this fixture declares none.
  REGISTERED_MODULES: [{ id: 'sample' }],
  mergeModuleWords: () => ({ en: {}, ru: {}, kk: {} }),
}))

vi.mock('@tanstack/react-query', () => ({
  useQuery: vi.fn((opts?: { queryKey?: readonly unknown[] }) => ({ data: opts?.queryKey?.includes('menu') ? SAMPLE_MENU : undefined })),
}))

vi.mock('@/auth/AuthContext', () => ({
  useAuth: vi.fn(),
}))

vi.mock('@/hooks/useInstalledModules', () => ({
  useInstalledModules: vi.fn(),
}))

vi.mock('@/api/client', () => ({
  client: { get: vi.fn(() => Promise.resolve({ items: [] })) },
}))

function testSession(): UserSession {
  return {
    token: 'tok',
    display_name: 'Test User',
    loginSource: null,
    tenant_slug: 'acme',
    tenant_display_name: 'Acme Co',
    tenant_id: 'tid-acme',
    tenant_type: 'production',
  }
}

afterEach(() => {
  cleanup()
  vi.restoreAllMocks()
})

async function renderAppShellAs(fixture: AccessFixtureName, installedModules: Array<{ module_id: string; version: string }> = []) {
  vi.resetModules()

  const { useAuth } = await import('@/auth/AuthContext')
  const { useInstalledModules } = await import('@/hooks/useInstalledModules')
  vi.mocked(useAuth).mockReturnValue({
    session: testSession(),
    isAuthenticated: true,
    isLoading: false,
    loginSource: null,
    login: vi.fn(),
    logout: vi.fn(),
    setSession: vi.fn(),
    switchTenant: vi.fn(),
    switchingToTenantSlug: null,
  })
  vi.mocked(useInstalledModules).mockReturnValue({
    data: installedModules,
    isLoading: false,
    error: null,
    isError: false,
    isSuccess: true,
    status: 'success',
    fetchStatus: 'idle',
    isFetched: true,
    isFetchedAfterMount: true,
    isPending: false,
    isRefetching: false,
    isLoadingError: false,
    isPlaceholderData: false,
    isRefetchError: false,
    refetch: vi.fn(),
    failureCount: 0,
    failureReason: null,
    isInitialLoading: false,
    isPaused: false,
    dataUpdatedAt: 0,
    errorUpdatedAt: 0,
    receive: vi.fn(),
    promise: Promise.resolve({ data: installedModules }),
  } as never)

  const { BrandingProvider } = await import('@/theming/BrandingProvider')
  const { AppShell } = await import('../AppShell')
  const { AccessStateProvider } = await import('@/auth/access/AccessContext')
  const { accessState } = await import('@/auth/access/fixtures')

  render(
    <MemoryRouter initialEntries={['/instances']}>
      <BrandingProvider>
        <AccessStateProvider state={accessState(fixture)}>
          <AppShell />
        </AccessStateProvider>
      </BrandingProvider>
    </MemoryRouter>,
  )
}

describe('AppShell installed-module nav', () => {
  it('shows an installed module nav item for the roles it grants', async () => {
    await renderAppShellAs('candidate', [{ module_id: 'sample', version: '1.0.0' }])
    await waitFor(() => expect(screen.getByText('Sample')).toBeInTheDocument())
    expect(screen.getByRole('link', { name: 'Sample' })).toHaveAttribute('href', '/sample')
  })

  it('F3 (T-5104): a module entry with no icon of its own keeps its letter glyph', async () => {
    await renderAppShellAs('candidate', [{ module_id: 'sample', version: '1.0.0' }])
    await waitFor(() => expect(screen.getByRole('link', { name: 'Sample' })).toBeInTheDocument())
    expect(screen.getByRole('link', { name: 'Sample' }).querySelector('[data-testid="nav-glyph"]')?.textContent).toBe('S')
  })

  it('hides a module nav item when the tenant has not installed it', async () => {
    await renderAppShellAs('candidate', [])
    await waitFor(() => expect(screen.getByTestId('user-menu-trigger')).toBeInTheDocument())
    // With no installed modules, neither module-provided nav item appears.
    expect(screen.queryByText('Sample')).not.toBeInTheDocument()
    expect(screen.queryByText('Exams')).not.toBeInTheDocument()
  })

  // GH 3650 / REQ-675 (P3): the import nav item needs the permission and an installed module listing a type.
  it('shows the import nav item for EntitiesRecordsImport when a module lists an import type', async () => {
    await renderAppShellAs('tenantAdmin', [{ module_id: 'sample', version: '1.0.0' }])
    // REQ-945: the entry sits in the branch Reference data, so the branch is open first.
    fireEvent.click(await screen.findByRole('button', { name: 'Reference data' }))
    await waitFor(() => expect(screen.getByRole('link', { name: 'Import data' })).toHaveAttribute('href', '/admin/import'))
  })

  it('hides the import nav item without EntitiesRecordsImport', async () => {
    await renderAppShellAs('candidate', [{ module_id: 'sample', version: '1.0.0' }])
    await waitFor(() => expect(screen.getByRole('link', { name: 'Sample' })).toBeInTheDocument())
    expect(screen.queryByRole('link', { name: 'Import data' })).not.toBeInTheDocument()
  })

  it('hides the import nav item when no installed module lists an import type', async () => {
    await renderAppShellAs('tenantAdmin', [])
    await waitFor(() => expect(screen.getByTestId('user-menu-trigger')).toBeInTheDocument())
    // REQ-945: the entry sits in the group Reference data. With no module listing an import type that group holds
    // one visible entry (Dictionaries), and a group with one visible entry is drawn as that entry (R1.7): there is
    // no branch the entry could hide in. The sibling of the group is drawn as a link, and the entry is not drawn.
    expect(screen.queryByRole('button', { name: 'Reference data' })).not.toBeInTheDocument()
    expect(screen.getByRole('link', { name: 'Dictionaries' })).toBeInTheDocument()
    expect(screen.queryByRole('link', { name: 'Import data' })).not.toBeInTheDocument()
  })
})
