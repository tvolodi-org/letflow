// @vitest-environment jsdom
/**
 * T-3300 (START-3): the Start action. A click on a menu entry starts one instance (no variables, no idempotency key) and
 * opens its first task in the task detail; a process without a first task opens the instance page; the same button sits
 * on the definition page and the instance page. The real shell and route tree render; only `fetch` is faked.
 */
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { act, cleanup, render, screen, waitFor, within } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import { StrictMode } from 'react'
import { createMemoryRouter, RouterProvider } from 'react-router-dom'
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import { AuthContext, type AuthContextValue } from '@/auth/AuthContext'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import { accessState, type AccessFixtureName } from '@/auth/access/fixtures'
import type { AccessState } from '@/auth/access/types'
import { AppShell } from '@/components/layout/AppShell'
import { feedbackMessages } from '@/components/ui/feedbackMessages'
import { useUiLocaleStore, UI_LOCALES } from '@/i18n/uiLocaleStore'
import { appRoutes } from '@/router'
import { startEntryMessages } from '../startEntryMessages'
expect.extend(jestDomMatchers)

const auth = {
  session: { tenant_id: 't1', token: 't', display_name: 'Test User', loginSource: null, tenant_slug: 'demo', tenant_display_name: 'Demo', tenant_type: 'production' },
  isAuthenticated: true, isLoading: false, loginSource: null,
  login: async () => undefined, logout: () => undefined, setSession: () => undefined,
  switchTenant: async () => 'ok', switchingToTenantSlug: null,
} as unknown as AuthContextValue

const entry = (name: string, may_start = true) => ({ name, group: 'work', may_start, label: { en: `${name} en`, ru: `${name} ru`, kk: `${name} kk` } })
const task = (id: string, over: Record<string, unknown> = {}) => ({
  id, instance_id: 'new-1', token_id: 'k', node_id: 'form', node_name: `Node ${id}`, status: 'PENDING',
  assignee_type: 'STARTER', is_starter: true, created_at: '2026-11-29T00:00:00Z', ...over,
})
const instance = (id: string) => ({ instance_id: id, definition_id: 'd1', status: 'ACTIVE', current_nodes: [], variables: { marker: id }, started_at: '2026-11-29T00:00:00Z' })
const definition = (status: string) => ({
  id: 'd1', name: 'leave', version: '1.0.0', status, graph: { nodes: [], edges: [] },
  created_by: 'u', created_at: '2026-11-01T00:00:00Z', updated_at: '2026-11-01T00:00:00Z',
})

interface Call { method: string; path: string; query: URLSearchParams; body: unknown; headers: Headers }
type Reply = { status: number; body: unknown }
let calls: Call[]
let entries: ReturnType<typeof entry>[]
let tasks: Reply
let startReply: () => Promise<Reply>
let definitionStatus: string

beforeEach(() => {
  calls = []
  entries = [entry('leave')]
  tasks = { status: 200, body: { items: [task('task-1')], next_cursor: null } }
  startReply = async () => ({ status: 201, body: { instance_id: 'new-1', status: 'ACTIVE' } })
  definitionStatus = 'ACTIVE'
  vi.stubGlobal('fetch', vi.fn(async (input: RequestInfo | URL, init?: RequestInit) => {
    const url = new URL(String(input instanceof Request ? input.url : input), 'http://x')
    const method = init?.method ?? 'GET'
    const path = url.pathname
    calls.push({ method, path, query: url.searchParams, body: init?.body ? JSON.parse(String(init.body)) : undefined, headers: new Headers(init?.headers) })
    let reply: Reply = { status: 200, body: { items: [], installed_modules: [], next_cursor: null, count: 0 } }
    if (path === '/api/v1/definitions/startable') reply = { status: 200, body: { items: entries, truncated: false } }
    else if (path === '/api/v1/instances' && method === 'POST') reply = await startReply()
    else if (path === '/api/v1/tasks') reply = tasks
    else if (path === '/api/v1/tasks/task-1' || path === '/api/v1/tasks/task-2') reply = { status: 200, body: task(path.split('/').pop()!) }
    else if (/^\/api\/v1\/instances\/[^/]+$/.test(path)) reply = { status: 200, body: instance(path.split('/').pop()!) }
    else if (path === '/api/v1/definitions/d1') reply = { status: 200, body: definition(definitionStatus) }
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

function mount(path = '/help/start', access: AccessFixtureName | AccessState = 'operator', strict = false) {
  const qc = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  // A data router, as in the app: the definition editor blocks navigation with unsaved changes.
  const children = appRoutes.find((r) => r.path === '/')?.children ?? []
  router = createMemoryRouter([{ element: <AppShell />, children }], { initialEntries: [path] })
  const tree = (
    <QueryClientProvider client={qc}>
      <AuthContext.Provider value={auth}>
        <AccessStateProvider state={typeof access === 'string' ? accessState(access) : access}>
          <RouterProvider router={router} />
        </AccessStateProvider>
      </AuthContext.Provider>
    </QueryClientProvider>
  )
  return render(strict ? <StrictMode>{tree}</StrictMode> : tree)
}

const starts = () => calls.filter((c) => c.method === 'POST' && c.path === '/api/v1/instances')
const taskReads = () => calls.filter((c) => c.path === '/api/v1/tasks')
const menuEntry = () => screen.findByRole('link', { name: 'leave en' })
const settle = () => new Promise((r) => setTimeout(r, 30))

describe('T-3300 the menu entry starts the process', () => {
  it('SA1 a click starts one instance without variables or idempotency key and opens its first task', async () => {
    mount('/help/start', 'operator', true)
    await userEvent.click(await menuEntry())
    expect(await screen.findByTestId('task-detail-title')).toHaveTextContent('Node task-1')
    expect(at()).toBe('/tasks?task=task-1')
    expect(starts()).toHaveLength(1)
    expect(starts()[0].body).toEqual({ definition_name: 'leave', initial_variables: {} })
    expect([...starts()[0].headers.keys()].filter((k) => k.includes('idempotency'))).toEqual([])
    expect(taskReads()[0].query.get('instance_id')).toBe('new-1')
    expect(taskReads()[0].query.get('status')).toBe('PENDING')
  })

  it('SA2 each further click is one more start', async () => {
    mount()
    await userEvent.click(await menuEntry())
    await screen.findByTestId('task-detail-panel')
    await userEvent.click(await menuEntry())
    await waitFor(() => expect(starts()).toHaveLength(2))
    await waitFor(() => expect(at()).toBe('/tasks?task=task-1'))
  })

  it('SA3 the own task is opened before a role task, and a task of another person never', async () => {
    const other = task('task-x', { assignee_type: 'USER', assignee_ref: 'someone-else', is_starter: undefined })
    const role = task('task-2', { assignee_type: 'ROLE', assignee_ref: 'APPROVER', is_starter: undefined })
    tasks = { status: 200, body: { items: [other, role, task('task-1')] } }
    mount()
    await userEvent.click(await menuEntry())
    await waitFor(() => expect(at()).toBe('/tasks?task=task-1'))
    cleanup()
    tasks = { status: 200, body: { items: [other, role] } }
    mount()
    await userEvent.click(await menuEntry())
    await waitFor(() => expect(at()).toBe('/tasks?task=task-2'))
    cleanup()
    tasks = { status: 200, body: { items: [other] } }
    mount()
    await userEvent.click(await menuEntry())
    await waitFor(() => expect(at()).toBe('/instances/new-1'))
  })

  it('SA4 a process without a first task, or an unreadable task list, opens the instance page after ONE start', async () => {
    for (const reply of [{ status: 200, body: { items: [] } }, { status: 500, body: { title: 'x' } }]) {
      tasks = reply
      calls = []
      mount()
      await userEvent.click(await menuEntry())
      await waitFor(() => expect(at()).toBe('/instances/new-1'))
      expect(starts()).toHaveLength(1)
      cleanup()
    }
  })

  it('SA5 a caller without TasksRead goes to the instance page, not to a task', async () => {
    mount('/help/start', { status: 'ready', info: { roles: [], platform_tenant: false, permissions: ['InstancesStart', 'InstancesRead'] } })
    await userEvent.click(await menuEntry())
    await waitFor(() => expect(at()).toBe('/instances/new-1'))
    await settle()
    expect(at()).toBe('/instances/new-1')
  })

  it('SA6 opening the address starts nothing; the button starts once however often it is clicked', async () => {
    let release: (r: Reply) => void = () => undefined
    startReply = () => new Promise((resolve) => { release = resolve })
    mount('/start/leave')
    const button = await screen.findByTestId('start-entry-button')
    await settle()
    expect(starts()).toHaveLength(0)
    await userEvent.click(button)
    await userEvent.click(button)
    expect(button).toHaveTextContent(startEntryMessages.en.starting)
    expect(starts()).toHaveLength(1)
    await act(async () => release({ status: 201, body: { instance_id: 'new-1' } }))
    await waitFor(() => expect(at()).toBe('/tasks?task=task-1'))
  })

  it('SA7 a refused start says so in en, ru and kk without the server text, stays, and the button tries again', async () => {
    startReply = async () => ({ status: 404, body: { title: 'definition xyz not found' } })
    mount()
    await userEvent.click(await menuEntry())
    const error = await screen.findByTestId('start-entry-error')
    for (const locale of UI_LOCALES) {
      act(() => useUiLocaleStore.getState().setLocaleTransient(locale))
      expect(error).toHaveTextContent(startEntryMessages[locale].unavailable)
      expect(error.textContent).not.toContain('xyz')
    }
    act(() => useUiLocaleStore.getState().setLocaleTransient('en'))
    expect(at()).toBe('/start/leave')
    await settle()
    expect(starts()).toHaveLength(1)
    for (const [status, text] of [[500, startEntryMessages.en.failed], [429, feedbackMessages.en.saveRateLimitNoWait]] as const) {
      startReply = async () => ({ status, body: { title: 'boom' } })
      await userEvent.click(screen.getByTestId('start-entry-button'))
      await waitFor(() => expect(screen.getByTestId('start-entry-error')).toHaveTextContent(text))
    }
    startReply = async () => ({ status: 201, body: { instance_id: 'new-1' } })
    await userEvent.click(screen.getByTestId('start-entry-button'))
    await waitFor(() => expect(at()).toBe('/tasks?task=task-1'))
  })

  it('SA8 a listed process that nobody can start now is not started by the click', async () => {
    entries = [entry('leave', false)]
    mount()
    await userEvent.click(await menuEntry())
    await screen.findByTestId('start-entry-blocked')
    await settle()
    expect(starts()).toHaveLength(0)
  })

  it('SA9 a caller who left the page during the start is not pulled back', async () => {
    let release: (r: Reply) => void = () => undefined
    startReply = () => new Promise((resolve) => { release = resolve })
    mount()
    await userEvent.click(await menuEntry())
    await waitFor(() => expect(starts()).toHaveLength(1))
    await act(() => router.navigate('/help/start'))
    await act(async () => release({ status: 201, body: { instance_id: 'new-1' } }))
    await settle()
    expect(at()).toBe('/help/start')
  })
})

describe('T-3300 the Start button of the definition page and the instance page', () => {
  for (const [page, path] of [['definition', '/definitions/d1'], ['instance', '/instances/old-1']] as const) {
    it(`SB1 ${page} page: the button starts the process and opens its first task`, async () => {
      mount(path)
      await userEvent.click(await screen.findByTestId('start-process-button'))
      await waitFor(() => expect(at()).toBe('/tasks?task=task-1'))
      expect(starts()).toHaveLength(1)
      expect(starts()[0].body).toEqual({ definition_name: 'leave', initial_variables: {} })
    })

    it(`SB2 ${page} page: no button for a process the server does not list, disabled with the reason when blocked`, async () => {
      entries = [entry('other')]
      mount(path)
      await waitFor(() => expect(calls.some((c) => c.path === '/api/v1/definitions/d1')).toBe(true))
      await settle()
      expect(screen.queryByTestId('start-process-button')).toBeNull()
      cleanup()
      entries = [entry('leave', false)]
      mount(path)
      expect(await screen.findByTestId('start-process-button')).toBeDisabled()
      expect(screen.getByTestId('start-process-blocked')).toHaveTextContent(startEntryMessages.en.blocked)
    })

    it(`SB3 ${page} page: a caller without InstancesStart has no button`, async () => {
      mount(path, { status: 'ready', info: { roles: [], platform_tenant: false, permissions: ['DefinitionsRead', 'InstancesRead'] } })
      await waitFor(() => expect(calls.some((c) => c.path === '/api/v1/definitions/d1')).toBe(true))
      await settle()
      expect(screen.queryByTestId('start-process-button')).toBeNull()
    })
  }

  it('SB4 a definition version that is not active has no button', async () => {
    definitionStatus = 'DEPRECATED'
    mount('/definitions/d1')
    await waitFor(() => expect(calls.some((c) => c.path === '/api/v1/definitions/d1')).toBe(true))
    await settle()
    expect(screen.queryByTestId('start-process-button')).toBeNull()
  })

  it('SB5 from an instance without a first task the NEW instance page shows the new instance only', async () => {
    tasks = { status: 200, body: { items: [] } }
    mount('/instances/old-1')
    await userEvent.click(await screen.findByTestId('start-process-button'))
    await waitFor(() => expect(at()).toBe('/instances/new-1'))
    await waitFor(() => expect(within(document.body).getByText(/"marker": "new-1"/)).toBeInTheDocument())
    expect(screen.queryByText(/"marker": "old-1"/)).toBeNull()
  })

  it('SB6 a refused start is said next to the button', async () => {
    startReply = async () => ({ status: 403, body: { title: 'no' } })
    mount('/instances/old-1')
    await userEvent.click(await screen.findByTestId('start-process-button'))
    expect(await screen.findByTestId('start-process-error')).toHaveTextContent(startEntryMessages.en.unavailable)
    expect(at()).toBe('/instances/old-1')
  })
})
