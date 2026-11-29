// @vitest-environment jsdom
/**
 * T-3303 (START-6, P6): the Cancel action on the first task. A user who started a process from a menu
 * entry and walked away can cancel the instance from the task itself: the button shows on a PENDING
 * task the caller started (`is_starter`) and the caller may cancel (`InstancesCancel`), it asks for a
 * confirmation, and the confirmation calls the EXISTING instance cancel (`POST /instances/:id/cancel`).
 * The real shell and route tree render; only `fetch` is faked.
 */
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { cleanup, render, screen, waitFor } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import { createMemoryRouter, RouterProvider } from 'react-router-dom'
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import { AuthContext, type AuthContextValue } from '@/auth/AuthContext'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import { ACCESS_FIXTURES, accessState } from '@/auth/access/fixtures'
import type { AccessState } from '@/auth/access/types'
import { AppShell } from '@/components/layout/AppShell'
import { useUiLocaleStore } from '@/i18n/uiLocaleStore'
import { appRoutes } from '@/router'
import { TASK_MESSAGES } from '../taskMessages'
expect.extend(jestDomMatchers)

const ME = 'user-me'

const auth = {
  session: { tenant_id: 't1', token: 't', display_name: 'Test User', loginSource: null, tenant_slug: 'demo', tenant_display_name: 'Demo', tenant_type: 'production' },
  isAuthenticated: true, isLoading: false, loginSource: null,
  login: async () => undefined, logout: () => undefined, setSession: () => undefined,
  switchTenant: async () => 'ok', switchingToTenantSlug: null,
} as unknown as AuthContextValue

const task = (over: Record<string, unknown> = {}) => ({
  id: 'task-1', instance_id: 'inst-1', token_id: 'k', node_id: 'form', node_name: 'Register tenant',
  definition_name: 'platform.register_tenant', status: 'PENDING', assignee_type: 'STARTER',
  assignee_ref: 'HEAD_OF_UNIT', is_starter: true, created_at: '2026-11-29T00:00:00Z',
  form_schema: { type: 'object', required: ['slug'], properties: { slug: { type: 'string', title: 'Slug' } } },
  ...over,
})

interface Call { method: string; path: string; body: unknown }
let calls: Call[]
let currentTask: Record<string, unknown>
let cancelStatus: number

beforeEach(() => {
  calls = []
  currentTask = task()
  cancelStatus = 200
  vi.stubGlobal('fetch', vi.fn(async (input: RequestInfo | URL, init?: RequestInit) => {
    const url = new URL(String(input instanceof Request ? input.url : input), 'http://x')
    const method = init?.method ?? 'GET'
    const path = url.pathname
    calls.push({ method, path, body: init?.body ? JSON.parse(String(init.body)) : undefined })
    let status = 200
    let body: unknown = { items: [], installed_modules: [], next_cursor: null, count: 0 }
    if (path === '/api/v1/tasks/task-1') body = currentTask
    else if (path === '/api/v1/tasks/inbox') body = { items: [currentTask], next_cursor: null }
    else if (path === '/api/v1/instances/inst-1/cancel' && method === 'POST') {
      status = cancelStatus
      body = {}
    }
    return new Response(JSON.stringify(body), { status, headers: { 'content-type': 'application/json' } })
  }))
  useUiLocaleStore.getState().setLocaleTransient('en')
})

afterEach(() => {
  cleanup()
  vi.unstubAllGlobals()
  window.localStorage.clear()
  useUiLocaleStore.getState().reloadFromEnvironment()
})

function mount(access: AccessState) {
  const qc = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  const children = appRoutes.find((r) => r.path === '/')?.children ?? []
  const router = createMemoryRouter([{ element: <AppShell />, children }], { initialEntries: ['/tasks?task=task-1'] })
  const tree = (
    <QueryClientProvider client={qc}>
      <AuthContext.Provider value={auth}>
        <AccessStateProvider state={access}>
          <RouterProvider router={router} />
        </AccessStateProvider>
      </AuthContext.Provider>
    </QueryClientProvider>
  )
  return render(tree)
}

/** The operator fixture WITHOUT `InstancesCancel`: the caller may complete the task but not cancel. */
const operatorWithoutCancel: AccessState = {
  status: 'ready',
  info: {
    ...ACCESS_FIXTURES.operator,
    permissions: ACCESS_FIXTURES.operator.permissions.filter((p) => p !== 'InstancesCancel'),
    user_id: ME,
  },
} as AccessState

const cancels = () => calls.filter((c) => c.method === 'POST' && c.path.endsWith('/cancel'))
const cancelButton = () => screen.queryByTestId('task-cancel-button')

describe('T-3303 the Cancel action on the first task', () => {
  it('TC1 the starter of a pending task sees the Cancel action and it asks before it cancels', async () => {
    mount(accessState('operator', ME))

    const button = await screen.findByTestId('task-cancel-button')
    expect(button).toHaveTextContent(TASK_MESSAGES.en.cancel)

    await userEvent.click(button)

    const dialog = await screen.findByTestId('confirm-dialog')
    expect(dialog).toHaveTextContent(TASK_MESSAGES.en.cancelTitle)
    expect(cancels()).toHaveLength(0)

    await userEvent.click(screen.getByRole('button', { name: TASK_MESSAGES.en.cancelConfirm }))

    await waitFor(() => expect(cancels()).toHaveLength(1))
    expect(cancels()[0].path).toBe('/api/v1/instances/inst-1/cancel')
  })

  it('TC2 a task the caller did not start has no Cancel action', async () => {
    currentTask = task({ is_starter: false })
    mount(accessState('operator', ME))

    await screen.findByTestId('task-detail-panel')
    expect(cancelButton()).toBeNull()
  })

  it('TC3 a caller without InstancesCancel has no Cancel action, although the task is theirs', async () => {
    mount(operatorWithoutCancel)

    await screen.findByTestId('task-detail-panel')
    expect(cancelButton()).toBeNull()
  })

  it('TC4 a task that is no longer pending has no Cancel action', async () => {
    currentTask = task({ status: 'COMPLETED' })
    mount(accessState('operator', ME))

    await screen.findByTestId('task-detail-panel')
    expect(cancelButton()).toBeNull()
  })

  it('TC5 the action carries its own labels in Russian and Kazakh', async () => {
    useUiLocaleStore.getState().setLocaleTransient('ru')
    mount(accessState('operator', ME))

    const button = await screen.findByTestId('task-cancel-button')
    expect(button).toHaveTextContent(TASK_MESSAGES.ru.cancel)

    useUiLocaleStore.getState().setLocaleTransient('kk')
    await waitFor(() => expect(screen.getByTestId('task-cancel-button')).toHaveTextContent(TASK_MESSAGES.kk.cancel))
  })

  it('TC6 a refused cancel is reported as readable text and nothing is cancelled twice', async () => {
    cancelStatus = 409
    mount(accessState('operator', ME))

    await userEvent.click(await screen.findByTestId('task-cancel-button'))
    await userEvent.click(screen.getByRole('button', { name: TASK_MESSAGES.en.cancelConfirm }))

    await waitFor(() => expect(screen.getByText(TASK_MESSAGES.en.cancelFailed)).toBeTruthy())
    expect(cancels()).toHaveLength(1)
  })
})
