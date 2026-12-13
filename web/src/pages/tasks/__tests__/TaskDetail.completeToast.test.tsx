// @vitest-environment jsdom
/** T-4523: the success toast of a completed task does not wait for the re-read of the instance. */
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react'
import { createMemoryRouter, RouterProvider } from 'react-router-dom'
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import { AuthContext, type AuthContextValue } from '@/auth/AuthContext'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import { accessState } from '@/auth/access/fixtures'
import { AppShell } from '@/components/layout/AppShell'
import { clearAllToasts, getToastSnapshot } from '@/hooks/useToast'
import { useUiLocaleStore } from '@/i18n/uiLocaleStore'
import { appRoutes } from '@/router'
expect.extend(jestDomMatchers)

const auth = {
  session: { tenant_id: 't1', token: 't', display_name: 'Test User', loginSource: null, tenant_slug: 'demo', tenant_display_name: 'Demo', tenant_type: 'production' },
  isAuthenticated: true, isLoading: false, loginSource: null,
  login: async () => undefined, logout: () => undefined, setSession: () => undefined,
  switchTenant: async () => 'ok', switchingToTenantSlug: null,
} as unknown as AuthContextValue

const task = {
  id: 'task-1', instance_id: 'inst-1', token_id: 'k', node_id: 'tenant_data', node_name: 'Register tenant',
  definition_name: 'platform.register_tenant', status: 'PENDING', assignee_type: 'STARTER',
  assignee_ref: 'HEAD_OF_UNIT', is_starter: true, created_at: '2026-11-29T00:00:00Z',
  form_schema: { type: 'object', required: ['slug'], properties: { slug: { type: 'string', title: 'slug' } } },
}

let release: () => void
let releaseReads: () => void
let slowReads: Promise<void>

beforeEach(() => {
  clearAllToasts()
  slowReads = new Promise<void>((resolve) => { releaseReads = resolve })
  const gate = new Promise<void>((resolve) => { release = resolve })
  vi.stubGlobal('fetch', vi.fn(async (input: RequestInfo | URL, init?: RequestInit) => {
    const url = new URL(String(input instanceof Request ? input.url : input), 'http://x')
    const method = init?.method ?? 'GET'
    let body: unknown = { items: [], installed_modules: [], next_cursor: null, count: 0 }
    if (url.pathname === '/api/v1/tasks/task-1') body = task
    else if (url.pathname === '/api/v1/tasks/inbox') body = { items: [task], next_cursor: null }
    else if (url.pathname === '/api/v1/tasks/task-1/complete' && method === 'POST') {
      await gate
      body = { instance_id: 'inst-1' }
    } else if (url.pathname === '/api/v1/instances/inst-1' || url.pathname.startsWith('/api/v1/instances/inst-1/')) {
      await slowReads
    }
    return new Response(JSON.stringify(body), { status: 200, headers: { 'content-type': 'application/json' } })
  }))
  useUiLocaleStore.getState().setLocaleTransient('en')
})

afterEach(() => {
  cleanup()
  clearAllToasts()
  vi.unstubAllGlobals()
  useUiLocaleStore.getState().reloadFromEnvironment()
})

describe('T-4523 success toast after completion', () => {
  it('is raised before the slow re-read of the instance ends', async () => {
    const qc = new QueryClient({ defaultOptions: { queries: { retry: false } } })
    const children = appRoutes.find((r) => r.path === '/')?.children ?? []
    const router = createMemoryRouter([{ element: <AppShell />, children }], { initialEntries: ['/tasks?task=task-1'] })
    const view = render(
      <QueryClientProvider client={qc}>
        <AuthContext.Provider value={auth}>
          <AccessStateProvider state={accessState('operator', 'user-me')}>
            <RouterProvider router={router} />
          </AccessStateProvider>
        </AuthContext.Provider>
      </QueryClientProvider>,
    )
    await screen.findByTestId('form-field-slug')
    fireEvent.click(await screen.findByTestId('task-complete-button'))
    release()
    await waitFor(() => expect(getToastSnapshot().some((t) => t.variant === 'success')).toBe(true))
    releaseReads()
    view.unmount()
  })
})
