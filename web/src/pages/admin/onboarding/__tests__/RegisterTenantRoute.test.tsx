// @vitest-environment jsdom
/**
 * T-3403 (START-5b, the web half of P5 part 2): the register-tenant screen follows what the SERVER shows.
 *
 * The server's menu (`GET /api/v1/definitions/startable`) carries the entry of `platform.register_tenant` only when the
 * definition v4 is seeded (the switch `LETFLOW_SEED_REGISTER_TENANT_V4` is off by default). With the entry in the menu:
 * the old URL `/admin/onboarding/new` goes to that entry (the process starts, its first task opens) and the static nav
 * item "Register Tenant" is not shown. Without the entry (the switch off: v3 is seeded) the page, the route and the nav
 * item stay exactly as they are. A menu that cannot be read shows the old page (fail safe).
 *
 * The real shell and the real route tree render; only `fetch` is faked.
 */
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { cleanup, render, screen, waitFor, within } from '@testing-library/react'
import { createMemoryRouter, RouterProvider } from 'react-router-dom'
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import { AuthContext, type AuthContextValue } from '@/auth/AuthContext'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import { accessState } from '@/auth/access/fixtures'
import type { AccessState } from '@/auth/access/types'
import { AppShell } from '@/components/layout/AppShell'
import { useUiLocaleStore } from '@/i18n/uiLocaleStore'
import { appRoutes } from '@/router'
expect.extend(jestDomMatchers)

const auth = {
  session: { tenant_id: 't1', token: 't', display_name: 'Test User', loginSource: null, tenant_slug: 'demo', tenant_display_name: 'Demo', tenant_type: 'production' },
  isAuthenticated: true, isLoading: false, loginSource: null,
  login: async () => undefined, logout: () => undefined, setSession: () => undefined,
  switchTenant: async () => 'ok', switchingToTenantSlug: null,
} as unknown as AuthContextValue

/** The entry of the definition v4 (lib/letflow/platform_processes/definition_v4.ex): the platform group, three languages. */
const REGISTER_TENANT_ENTRY = {
  name: 'platform.register_tenant',
  group: 'platform',
  may_start: true,
  label: { en: 'Register tenant', ru: 'Регистрация организации', kk: 'Ұйымды тіркеу' },
}
const OTHER_ENTRY = {
  name: 'leave_request',
  group: 'work',
  may_start: true,
  label: { en: 'Leave request', ru: 'Заявление на отпуск', kk: 'Демалысқа өтініш' },
}

const task = {
  id: 'task-1', instance_id: 'new-1', token_id: 'k', node_id: 'tenant_data', node_name: 'Tenant data', status: 'PENDING',
  assignee_type: 'STARTER', is_starter: true, created_at: '2026-11-30T00:00:00Z',
  form_schema: { type: 'object', required: ['slug'], properties: { slug: { type: 'string', title: 'Slug' } } },
}

interface Call { method: string; path: string; query: URLSearchParams; body: unknown }
let calls: Call[]
let startable: { status: number; body: unknown }

beforeEach(() => {
  calls = []
  startable = { status: 200, body: { items: [OTHER_ENTRY], truncated: false } }
  vi.stubGlobal('fetch', vi.fn(async (input: RequestInfo | URL, init?: RequestInit) => {
    const url = new URL(String(input instanceof Request ? input.url : input), 'http://x')
    const method = init?.method ?? 'GET'
    const path = url.pathname
    calls.push({ method, path, query: url.searchParams, body: init?.body ? JSON.parse(String(init.body)) : undefined })
    let reply: { status: number; body: unknown } = { status: 200, body: { items: [], installed_modules: [], next_cursor: null, count: 0 } }
    if (path === '/api/v1/definitions/startable') reply = startable
    else if (path === '/api/v1/instances' && method === 'POST') reply = { status: 201, body: { instance_id: 'new-1', status: 'ACTIVE' } }
    else if (path === '/api/v1/tasks') reply = { status: 200, body: { items: [task], next_cursor: null } }
    else if (path === '/api/v1/tasks/task-1') reply = { status: 200, body: task }
    else if (/^\/api\/v1\/instances\/[^/]+$/.test(path)) {
      reply = { status: 200, body: { instance_id: 'new-1', definition_id: 'd1', status: 'ACTIVE', current_nodes: [], variables: {}, started_at: '2026-11-30T00:00:00Z' } }
    }
    return new Response(JSON.stringify(reply.body), { status: reply.status, headers: { 'content-type': 'application/json' } })
  }))
  useUiLocaleStore.getState().setLocaleTransient('en')
})
afterEach(() => {
  cleanup()
  vi.unstubAllGlobals()
  window.localStorage.clear()
  useUiLocaleStore.getState().reloadFromEnvironment()
})

let router: ReturnType<typeof createMemoryRouter>
const at = () => router.state.location.pathname + router.state.location.search

/** The real shell and the real route tree settle after their reads (the menu of the server, the start of the
 *  process, the first task). On a busy machine that takes longer than the default budget of testing-library
 *  (1000 ms) — the file failed in the checks gate of 12 Dec 2026 with an expired wait, not with a wrong
 *  value — so the waits of this file carry the budget the repository uses for a slow render (see
 *  stockNegativeBalance.test.tsx). The assertions are unchanged. */
const SHELL_WAIT = { timeout: 10_000 }

/** The budget of a test (5000 ms by default in vitest) must outlast the wait above. */
const TEST_TIMEOUT = 20_000

function mount(path = '/admin/onboarding/new', access: AccessState | 'platformAdmin' = 'platformAdmin') {
  const qc = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  const children = appRoutes.find((r) => r.path === '/')?.children ?? []
  router = createMemoryRouter([{ element: <AppShell />, children }], { initialEntries: [path] })
  return render(
    <QueryClientProvider client={qc}>
      <AuthContext.Provider value={auth}>
        <AccessStateProvider state={typeof access === 'string' ? accessState(access) : access}>
          <RouterProvider router={router} />
        </AccessStateProvider>
      </AuthContext.Provider>
    </QueryClientProvider>,
  )
}

const nav = () => screen.getByRole('navigation', { name: /Main|Основная|Негізгі/ })
const starts = () => calls.filter((c) => c.method === 'POST' && c.path === '/api/v1/instances')
const staticEntry = () => nav().querySelector('a[href="/admin/onboarding/new"]')
const serverEntry = () => nav().querySelector('a[href="/start/platform.register_tenant"]')

describe('T-3403 the register-tenant screen follows the server menu', () => {
  it('RT1 the entry is not in the menu: the old page, the route and the nav item stay exactly as they are', async () => {
    mount()
    // The old page renders (its own heading and its own fields).
    expect(await screen.findByRole('heading', { name: 'Register Tenant' }, SHELL_WAIT)).toBeInTheDocument()
    expect(screen.getByLabelText('Slug')).toBeInTheDocument()
    expect(screen.getByLabelText('Hostname')).toBeInTheDocument()
    // The static nav item is shown.
    await waitFor(() => expect(staticEntry()).not.toBeNull(), SHELL_WAIT)
    expect(staticEntry()).toHaveTextContent('Register Tenant')
    // The route is not redirected and nothing is started.
    expect(at()).toBe('/admin/onboarding/new')
    expect(starts()).toHaveLength(0)
  }, TEST_TIMEOUT)

  it('RT2 the entry is in the menu: the old URL starts the process and opens its first task, and the static nav item is gone', async () => {
    startable = { status: 200, body: { items: [OTHER_ENTRY, REGISTER_TENANT_ENTRY], truncated: false } }
    mount()
    // The server-driven entry replaces the static item.
    await waitFor(() => expect(serverEntry()).not.toBeNull(), SHELL_WAIT)
    expect(staticEntry()).toBeNull()
    expect(serverEntry()).toHaveTextContent('Register tenant')
    // The old URL goes to the entry: one start of the process, no variables, and its first task opens.
    await waitFor(() => expect(starts()).toHaveLength(1), SHELL_WAIT)
    expect(starts()[0].body).toEqual({ definition_name: 'platform.register_tenant', initial_variables: {} })
    expect(await screen.findByTestId('task-detail-title', undefined, SHELL_WAIT)).toHaveTextContent('Tenant data')
    expect(at()).toBe('/tasks?task=task-1')
  }, TEST_TIMEOUT)

  it('RT3 a menu that cannot be read shows the old page (fail safe)', async () => {
    startable = { status: 500, body: { title: 'boom' } }
    mount()
    expect(await screen.findByRole('heading', { name: 'Register Tenant' }, SHELL_WAIT)).toBeInTheDocument()
    await waitFor(() => expect(calls.some((c) => c.path === '/api/v1/definitions/startable')).toBe(true), SHELL_WAIT)
    expect(at()).toBe('/admin/onboarding/new')
    expect(starts()).toHaveLength(0)
    // The static nav item stays: the server-driven entry could not be read.
    expect(staticEntry()).not.toBeNull()
  }, TEST_TIMEOUT)

  it('RT4 a caller who may not start processes keeps the old page and the old nav item', async () => {
    mount('/admin/onboarding/new', { status: 'ready', info: { roles: [], platform_tenant: true, permissions: ['TenantsManage'] } })
    expect(await screen.findByRole('heading', { name: 'Register Tenant' }, SHELL_WAIT)).toBeInTheDocument()
    expect(at()).toBe('/admin/onboarding/new')
    expect(starts()).toHaveLength(0)
    expect(calls.some((c) => c.path === '/api/v1/definitions/startable')).toBe(false)
    expect(within(nav()).getByText('Register Tenant')).toBeInTheDocument()
  }, TEST_TIMEOUT)
})
