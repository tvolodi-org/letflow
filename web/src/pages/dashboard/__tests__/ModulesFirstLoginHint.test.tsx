// @vitest-environment jsdom
/** T-4490: the first-login hint shows to a ModulesManage holder with no product module, in three languages, and
 *  hides when a product module is installed or the caller is not a holder. */
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, screen } from '@testing-library/react'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { MemoryRouter } from 'react-router-dom'
import { afterEach, describe, expect, it, vi } from 'vitest'
import { renderWithAccess } from '@/auth/access/testing'
import { useUiLocaleStore } from '@/i18n/uiLocaleStore'
import { ModulesFirstLoginHint } from '../ModulesFirstLoginHint'
expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({ useAuth: () => ({ isAuthenticated: true, session: { tenant_id: 'tid-1', tenant_slug: 't' } }) }))
const m = vi.hoisted(() => ({ list: vi.fn() }))
vi.mock('@/api/me', () => ({ meApi: { listInstalledModules: m.list } }))

function renderHint(fixture: 'tenantAdmin' | 'storekeeper') {
  const qc = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  return renderWithAccess(
    <QueryClientProvider client={qc}>
      <MemoryRouter>
        <ModulesFirstLoginHint />
      </MemoryRouter>
    </QueryClientProvider>,
    fixture,
  )
}

afterEach(() => {
  cleanup()
  useUiLocaleStore.getState().setLocaleTransient(null)
  vi.clearAllMocks()
})

const DEFAULTS = { installed_modules: [{ module_id: 'org', version: '1' }, { module_id: 'stock', version: '1' }] }

describe('first-login modules hint', () => {
  it('H1 shows three steps with links when only default modules are installed', async () => {
    m.list.mockResolvedValue(DEFAULTS)
    renderHint('tenantAdmin')
    const hint = await screen.findByTestId('modules-first-login-hint')
    expect(hint.querySelector('a[href="/admin/module-lifecycle"]')).not.toBeNull()
    expect(hint.querySelector('a[href="/admin/users"]')).not.toBeNull()
  })

  it('H2 is hidden when a product module is installed', async () => {
    m.list.mockResolvedValue({ installed_modules: [...DEFAULTS.installed_modules, { module_id: 'assets', version: '1' }] })
    renderHint('tenantAdmin')
    await vi.waitFor(() => expect(m.list).toHaveBeenCalled())
    expect(screen.queryByTestId('modules-first-login-hint')).toBeNull()
  })

  it('H3 is hidden for a caller without ModulesManage and sends no request', () => {
    m.list.mockResolvedValue(DEFAULTS)
    renderHint('storekeeper')
    expect(screen.queryByTestId('modules-first-login-hint')).toBeNull()
    expect(m.list).not.toHaveBeenCalled()
  })

  it('H4 speaks ru and kk', async () => {
    m.list.mockResolvedValue(DEFAULTS)
    useUiLocaleStore.getState().setLocaleTransient('ru')
    renderHint('tenantAdmin')
    expect(await screen.findByText(/Установите нужные модули/)).toBeInTheDocument()
    cleanup()
    useUiLocaleStore.getState().setLocaleTransient('kk')
    renderHint('tenantAdmin')
    expect(await screen.findByText(/Қажет модульдерді орнатыңыз/)).toBeInTheDocument()
  })
})
