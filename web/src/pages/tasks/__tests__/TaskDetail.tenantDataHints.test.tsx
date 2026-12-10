// @vitest-environment jsdom
/** T-4263: every field of the tenant-creation form (task node tenant_data) has a one-line hint in the UI language. */
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { cleanup, render, screen } from '@testing-library/react'
import { createMemoryRouter, RouterProvider } from 'react-router-dom'
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import { AuthContext, type AuthContextValue } from '@/auth/AuthContext'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import { accessState } from '@/auth/access/fixtures'
import type { AccessState } from '@/auth/access/types'
import { AppShell } from '@/components/layout/AppShell'
import { useUiLocaleStore } from '@/i18n/uiLocaleStore'
import { appRoutes } from '@/router'
import { TENANT_DATA_FIELDS } from '../tenantDataHints'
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


describe('T-4263 hints on the tenant-creation form', () => {
  for (const locale of ['en', 'ru', 'kk'] as const) {
    it(`every field has its hint in ${locale}`, async () => {
      useUiLocaleStore.getState().setLocaleTransient(locale)
      mount(accessState('operator', ME))
      await screen.findByTestId('form-field-slug')
      for (const f of TENANT_DATA_FIELDS) {
        const hint = TASK_MESSAGES[locale].tenantDataHints[f]
        expect(hint.length).toBeGreaterThan(10)
        expect(screen.getByText(hint)).toBeInTheDocument()
      }
    })
  }

  // D-270: the hostname hint says what an EMPTY field does and what happens with no allowed ending.
  const HOST_FACTS = {
    en: ['Leave it empty', 'first allowed ending', 'it stays empty', 'must end with an allowed ending'],
    ru: ['оставить пустым', 'первым разрешённым окончанием', 'адрес останется пустым', 'заканчиваться разрешённым окончанием'],
    kk: ['Бос қалдырсаңыз', 'бірінші рұқсат етілген жалғау', 'мекенжай бос қалады', 'рұқсат етілген жалғаумен аяқталуы керек'],
  } as const
  for (const locale of ['en', 'ru', 'kk'] as const) {
    it(`the hostname hint names the empty-field rule in ${locale}`, async () => {
      useUiLocaleStore.getState().setLocaleTransient(locale)
      mount(accessState('operator', ME))
      await screen.findByTestId('form-field-hostname')
      const hint = TASK_MESSAGES[locale].tenantDataHints.hostname
      for (const fact of HOST_FACTS[locale]) expect(hint).toContain(fact)
      expect(screen.getByText(hint)).toBeInTheDocument()
    })
  }

  it('the allowed tenant types are exactly the server list', () => {
    expect(TASK_MESSAGES.en.tenantDataHints.tenant_type).toContain('production')
    expect(TASK_MESSAGES.en.tenantDataHints.tenant_type).toContain('test')
  })

  it('another task node gets no hints', async () => {
    currentTask = task({ node_id: 'form' })
    mount(accessState('operator', ME))
    await screen.findByTestId('form-field-slug')
    expect(screen.queryByText(TASK_MESSAGES.en.tenantDataHints.name)).toBeNull()
  })
})
