// @vitest-environment jsdom
/** T-4268: a refused tenant-creation form shows the sentence under the matching field in every UI language; the task stays open. */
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
import { TASK_MESSAGES } from '../taskMessages'
expect.extend(jestDomMatchers)

const ME = 'user-me'
const SUFFIXES = ['letflow.qa.bizdala.com', 'x.test']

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
let completeCode = 'slug_taken'
let completeField = 'slug'

beforeEach(() => {
  calls = []
  currentTask = task()
  vi.stubGlobal('fetch', vi.fn(async (input: RequestInfo | URL, init?: RequestInit) => {
    const url = new URL(String(input instanceof Request ? input.url : input), 'http://x')
    const method = init?.method ?? 'GET'
    const path = url.pathname
    calls.push({ method, path, body: init?.body ? JSON.parse(String(init.body)) : undefined })
    let status = 200
    let body: unknown = { items: [], installed_modules: [], next_cursor: null, count: 0 }
    if (path === '/api/v1/tasks/task-1') body = currentTask
    else if (path === '/api/v1/tasks/inbox') body = { items: [currentTask], next_cursor: null }
    else if (path === '/api/v1/tasks/task-1/complete' && method === 'POST') {
      status = 422
      body = { type: 'about:blank', title: 'Unprocessable', status: 422, error: 'tenant_data_refused', field: completeField, code: completeCode, suffixes: SUFFIXES }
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



const CASES: Array<[string, string]> = [
  ['slug', 'slug_invalid'], ['slug', 'slug_reserved'], ['slug', 'slug_taken'], ['slug', 'slug_purged'],
  ['name', 'name_invalid'], ['hostname', 'hostname_invalid'], ['hostname', 'hostname_suffix'], ['hostname', 'hostname_no_suffix'], ['hostname', 'hostname_taken'],
  ['admin_email', 'email_invalid'], ['admin_email', 'provisioner_not_configured'],
]

describe('T-4268 refusal of the tenant-creation form', () => {
  for (const locale of ['en', 'ru', 'kk'] as const) {
    for (const [field, code] of CASES) {
      it(`${code} shows under ${field} in ${locale}`, async () => {
        completeField = field
        completeCode = code
        useUiLocaleStore.getState().setLocaleTransient(locale)
        mount(accessState('operator', ME))
        await screen.findByTestId('form-field-slug')
        fireEvent.click(await screen.findByTestId('task-complete-button'))
        const m = TASK_MESSAGES[locale]
        const text = (m.tenantDataRefusals as Record<string, string>)[code]
          .replace('{suffixes}', SUFFIXES.map((x) => '.' + x).join(m.tenantDataOr))
        expect(text.length).toBeGreaterThan(10)
        if (code === 'hostname_suffix') expect(text).toContain(`.letflow.qa.bizdala.com${m.tenantDataOr}.x.test`)
        const el = await screen.findByText(text)
        expect(el.closest('.lf-field')).toContainElement(screen.getByTestId(`form-field-${field}`))
        await waitFor(() => expect(screen.queryByTestId('task-error')).toBeNull())
      })
    }
  }
})
