// @vitest-environment jsdom
/**
 * T-5192 (GUI audit F31, BP-TENANT-ADMIN-19): the module lifecycle screen speaks the UI language.
 *
 * The read of 23 Dec 2026 found seven English literals in the screen: the texts of the uninstall half (the
 * rationale, the empty list) and of the reactivate half (the heading, the lede, the module id). They were written
 * straight into the component, so a ru or a kk administrator read English. Now the screen reads its texts from its
 * own catalog (`moduleInstallInfo.ts`) and the word of the version column from the glossary.
 */
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, render, screen, within } from '@testing-library/react'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { MemoryRouter } from 'react-router-dom'
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import { accessState } from '@/auth/access/fixtures'
import { GLOSSARY } from '@/i18n/glossary'
import { useUiLocaleStore, type UiLocale } from '@/i18n/uiLocaleStore'
import { moduleLifecycleMessages } from '../moduleInstallInfo'
expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({
    isAuthenticated: true,
    session: { token: 'tok', tenant_slug: 'fixture-co', tenant_id: 'tid-fixture-co', tenant_type: 'production' },
    logout: vi.fn(),
    switchTenant: vi.fn(),
    switchingToTenantSlug: null,
  }),
}))

// The list of the installed modules (the hook is a thin wrapper over the API; the API is
// covered by ModuleUninstallPage.test.tsx).
let installedModules: { module_id: string; version: string }[] = [{ module_id: 'org', version: 'alpha' }]
vi.mock('@/hooks/useInstalledModules', () => ({
  useInstalledModules: () => ({ data: installedModules, isLoading: false, isError: false, error: null, refetch: vi.fn() }),
}))

import ModuleUninstallPage from '../ModuleUninstallPage'

/** The English texts the screen carried before T-5192 (GUI audit F31). */
const OLD_ENGLISH = [
  'Rationale (required)',
  'No installed modules.',
  'Reactivate',
  'Uninstalled modules are not listed. Type the module id to reactivate it.',
  'This module still has running work and cannot be uninstalled.',
  'Finish or cancel the work and try again.',
  'Other installed modules depend on this one:',
]

beforeEach(() => {
  vi.stubEnv('VITE_MODULES_UNINSTALL_ENABLED', 'true')
  installedModules = [{ module_id: 'org', version: 'alpha' }]
})

afterEach(cleanup)

/** Renders the screen in the language. */
function renderPage(locale: UiLocale) {
  useUiLocaleStore.getState().setLocaleTransient(locale)
  const queryClient = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  return render(
    <QueryClientProvider client={queryClient}>
      <AccessStateProvider state={accessState('tenantAdmin')}>
        <MemoryRouter>
          <ModuleUninstallPage />
        </MemoryRouter>
      </AccessStateProvider>
    </QueryClientProvider>,
  )
}

/** Nothing of the old English texts is left on the screen. */
function expectNoEnglish() {
  const text = document.body.textContent ?? ''
  for (const literal of OLD_ENGLISH) {
    expect(text, `the screen still shows the English text '${literal}'`).not.toContain(literal)
  }
}

describe('T-5192 the module lifecycle screen speaks the UI language', () => {
  it('ru: no English literal on the screen', async () => {
    const t = moduleLifecycleMessages.ru
    renderPage('ru')

    expectNoEnglish()

    // the installed modules half
    expect(screen.getAllByText(t.rationaleRequired).length).toBeGreaterThan(0)
    const table = await screen.findByTestId('installed-modules-table')
    expect(within(table).getByRole('columnheader', { name: t.moduleCol })).toBeInTheDocument()
    expect(within(table).getByRole('columnheader', { name: GLOSSARY['admin.version'].ru })).toBeInTheDocument()
    // the reactivate half
    expect(screen.getByRole('heading', { name: t.reactivateHeading })).toBeInTheDocument()
    expect(screen.getByText(t.reactivateLede)).toBeInTheDocument()
    expect(screen.getByText(t.moduleIdLabel)).toBeInTheDocument()
    expect(screen.getByRole('button', { name: t.reactivateHeading })).toBeInTheDocument()
  })

  it('kk: same', async () => {
    const t = moduleLifecycleMessages.kk
    renderPage('kk')

    expectNoEnglish()

    expect(screen.getAllByText(t.rationaleRequired).length).toBeGreaterThan(0)
    const table = await screen.findByTestId('installed-modules-table')
    expect(within(table).getByRole('columnheader', { name: t.moduleCol })).toBeInTheDocument()
    expect(within(table).getByRole('columnheader', { name: GLOSSARY['admin.version'].kk })).toBeInTheDocument()
    expect(screen.getByRole('heading', { name: t.reactivateHeading })).toBeInTheDocument()
    expect(screen.getByText(t.reactivateLede)).toBeInTheDocument()
    expect(screen.getByText(t.moduleIdLabel)).toBeInTheDocument()
    expect(screen.getByRole('button', { name: t.reactivateHeading })).toBeInTheDocument()
  })

  it('en: unchanged text', async () => {
    const t = moduleLifecycleMessages.en
    renderPage('en')

    expect(screen.getAllByText('Rationale (required)').length).toBeGreaterThan(0)
    const table = await screen.findByTestId('installed-modules-table')
    expect(within(table).getByRole('columnheader', { name: 'Version' })).toBeInTheDocument()
    expect(screen.getByRole('heading', { name: 'Reactivate' })).toBeInTheDocument()
    expect(screen.getByText('Uninstalled modules are not listed. Type the module id to reactivate it.')).toBeInTheDocument()
    expect(screen.getByRole('button', { name: 'Reactivate' })).toBeInTheDocument()
    expect(t.reactivateHeading).toBe('Reactivate')
  })

  it('ru: the empty list of the installed modules is translated', async () => {
    const t = moduleLifecycleMessages.ru
    installedModules = []
    renderPage('ru')

    // the list of the installed modules is empty in this case
    expect(screen.getByText(t.noInstalledModules)).toBeInTheDocument()
    expectNoEnglish()
  })
})
