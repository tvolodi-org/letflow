// @vitest-environment jsdom
/** T-4272: the exact `output_variables` the tenant-creation form (task node tenant_data) posts. The UAT scenario
 *  BP-PLATFORM-01 (steps W1, W2) sends these same shapes through the API: an untouched field is ABSENT, a field typed in
 *  and cleared is the EMPTY STRING, an enum (tenant_type, language) is typed by hand (a text input, not a select). */
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react'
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

const ME = 'user-me'

const auth = {
  session: { tenant_id: 't1', token: 't', display_name: 'Test User', loginSource: null, tenant_slug: 'demo', tenant_display_name: 'Demo', tenant_type: 'production' },
  isAuthenticated: true, isLoading: false, loginSource: null,
  login: async () => undefined, logout: () => undefined, setSession: () => undefined,
  switchTenant: async () => 'ok', switchingToTenantSlug: null,
} as unknown as AuthContextValue

const task = (over: Record<string, unknown> = {}) => ({
  id: 'task-1', instance_id: 'inst-1', token_id: 'k', node_id: 'tenant_data', node_name: 'Register tenant',
  definition_name: 'platform.register_tenant', status: 'PENDING', assignee_type: 'STARTER',
  assignee_ref: 'HEAD_OF_UNIT', is_starter: true, created_at: '2026-11-29T00:00:00Z',
  form_schema: { type: 'object', required: ['slug', 'name'], properties: Object.fromEntries(['slug','name','hostname','realm_id','admin_email','tenant_type','language'].map((k) => [k, { type: 'string', title: k }])) },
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
    else if (path === '/api/v1/tasks/task-1/complete' && method === 'POST') body = { status: 'COMPLETED' }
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



const FIELDS = ['slug', 'name', 'hostname', 'realm_id', 'admin_email', 'tenant_type', 'language'] as const

const type = (field: string, value: string) =>
  fireEvent.change(screen.getByTestId(`form-field-${field}`), { target: { value } })

async function submitted(): Promise<Record<string, unknown>> {
  fireEvent.click(await screen.findByTestId('task-complete-button'))
  await waitFor(() => expect(calls.some((c) => c.path === '/api/v1/tasks/task-1/complete')).toBe(true))
  return (calls.find((c) => c.path === '/api/v1/tasks/task-1/complete')!.body as { output_variables: Record<string, unknown> }).output_variables
}

describe('T-4272 the payload the tenant-creation form really sends', () => {
  it('renders every field as a text input (no select for tenant_type or language)', async () => {
    mount(accessState('operator', ME))
    await screen.findByTestId('form-field-slug')
    for (const f of FIELDS) expect(screen.getByTestId(`form-field-${f}`).tagName).toBe('INPUT')
  })

  it('an untouched form sends an empty object: untouched fields are absent', async () => {
    mount(accessState('operator', ME))
    await screen.findByTestId('form-field-slug')
    expect(await submitted()).toEqual({})
  })

  it('every field filled, production and en: all seven keys with the typed text', async () => {
    mount(accessState('operator', ME))
    await screen.findByTestId('form-field-slug')
    const values = { slug: 'acme-x', name: 'Acme X', hostname: 'acme-x.example.test', realm_id: 'r1', admin_email: 'a@example.test', tenant_type: 'production', language: 'en' }
    for (const [k, v] of Object.entries(values)) type(k, v)
    expect(await submitted()).toEqual(values)
  })

  it('a field typed in and cleared is the empty string, not absent', async () => {
    mount(accessState('operator', ME))
    await screen.findByTestId('form-field-slug')
    type('slug', 'acme-x')
    type('realm_id', 'r1')
    type('realm_id', '')
    type('tenant_type', 'test')
    type('language', 'ru')
    type('language', '')
    expect(await submitted()).toEqual({ slug: 'acme-x', realm_id: '', tenant_type: 'test', language: '' })
  })
})
