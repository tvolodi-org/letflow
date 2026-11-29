// @vitest-environment jsdom
/**
 * T-3298 (START-2b): the side menu entries of the processes the caller may start (`GET /definitions/startable`), and the
 * page an entry opens. Hide, not forbid: an entry the server does not return is absent, and a caller without the start
 * permission gets no entry and no request. The real shell and the real route tree render.
 */
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { act, cleanup, render, screen, waitFor, within } from '@testing-library/react'
import { MemoryRouter, useRoutes } from 'react-router-dom'
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import { AuthContext, type AuthContextValue } from '@/auth/AuthContext'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import { accessState, type AccessFixtureName } from '@/auth/access/fixtures'
import { useUiLocaleStore, UI_LOCALES } from '@/i18n/uiLocaleStore'
import { instancesMessages } from '@/pages/instances/instancesMessages'
import { startEntryMessages } from '@/pages/start/startEntryMessages'
import { appRoutes } from '@/router'
import { AppShell } from '../AppShell'
import { navMessages } from '../navMessages'
import { startableNavItems } from '../startableNav'
expect.extend(jestDomMatchers)

const auth = {
  session: { tenant_id: 't1', token: 't', display_name: 'Test User', loginSource: null, tenant_slug: 'demo', tenant_display_name: 'Demo', tenant_type: 'production' },
  isAuthenticated: true, isLoading: false, loginSource: null,
  login: async () => undefined, logout: () => undefined, setSession: () => undefined,
  switchTenant: async () => 'ok', switchingToTenantSlug: null,
} as unknown as AuthContextValue

const entry = (name: string, group: string, may_start = true) => ({
  name,
  group,
  may_start,
  label: { en: `${name} en`, ru: `${name} ru`, kk: `${name} kk` },
})

let startable: { status: number; body: unknown }
let requested: string[]

beforeEach(() => {
  startable = { status: 200, body: { items: [entry('leave.request', 'work'), entry('register', 'platform'), entry('review', 'tenant_admin', false)], truncated: false } }
  requested = []
  vi.stubGlobal('fetch', vi.fn((input: RequestInfo | URL) => {
    const url = String(input instanceof Request ? input.url : input)
    requested.push(url)
    const isStartable = url.includes('/api/v1/definitions/startable')
    const reply = isStartable ? startable : { status: 200, body: { items: [], installed_modules: [], next_cursor: null } }
    return Promise.resolve(new Response(JSON.stringify(reply.body), { status: reply.status, headers: { 'content-type': 'application/json' } }))
  }))
  useUiLocaleStore.getState().setLocaleTransient('en')
})
afterEach(() => {
  cleanup()
  vi.unstubAllGlobals()
  window.localStorage.clear()
  useUiLocaleStore.getState().reloadFromEnvironment()
})

function Pages() {
  const children = appRoutes.find((r) => r.path === '/')?.children ?? []
  return useRoutes([{ element: <AppShell />, children }])
}

function mount(fixture: AccessFixtureName, at = '/help/start') {
  const qc = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  return render(
    <QueryClientProvider client={qc}>
      <AuthContext.Provider value={auth}>
        <AccessStateProvider state={accessState(fixture)}>
          <MemoryRouter initialEntries={[at]}>
            <Pages />
          </MemoryRouter>
        </AccessStateProvider>
      </AuthContext.Provider>
    </QueryClientProvider>,
  )
}

const nav = () => screen.getByRole('navigation', { name: /Main|Основная|Негізгі/ })
const group = (id: string) => within(screen.getByTestId(`nav-group-${id}`))
const asked = () => requested.some((u) => u.includes('/api/v1/definitions/startable'))

describe('T-3298 startable processes in the side menu', () => {
  it('SM1 builds one entry per startable process, in the group the entry names, linking to its start page', async () => {
    mount('platformAdmin')
    const work = await waitFor(() => group('work').getByRole('link', { name: 'leave.request en' }))
    expect(work).toHaveAttribute('href', '/start/leave.request')
    expect(group('platform').getByRole('link', { name: 'register en' })).toHaveAttribute('href', '/start/register')
    expect(group('tenantAdmin').getByRole('link', { name: 'review en' })).toHaveAttribute('href', '/start/review')
  })

  it('SM2 a "platform" entry of a tenant that is not the platform tenant goes to Work', async () => {
    mount('tenantAdmin')
    await waitFor(() => expect(group('work').getByRole('link', { name: 'register en' })).toBeInTheDocument())
    expect(screen.queryByTestId('nav-group-platform')).toBeNull()
  })

  it('SM3 the entry labels follow the language (en, ru, kk)', async () => {
    mount('platformAdmin')
    for (const locale of UI_LOCALES) {
      act(() => useUiLocaleStore.getState().setLocaleTransient(locale))
      await waitFor(() => expect(within(nav()).getByRole('link', { name: `leave.request ${locale}` })).toHaveAttribute('href', '/start/leave.request'))
    }
  })

  it('SM4 hide, not forbid: a caller without InstancesStart sees no entry and the list is not requested', async () => {
    mount('taskWorker')
    await waitFor(() => expect(within(nav()).getByText('My Tasks')).toBeInTheDocument())
    await new Promise((r) => setTimeout(r, 30))
    expect(asked()).toBe(false)
    expect(within(nav()).queryByRole('link', { name: / en$/ })).toBeNull()
  })

  it('SM5 an empty list or a failed read leaves the fixed menu alone', async () => {
    for (const reply of [{ status: 200, body: { items: [], truncated: false } }, { status: 500, body: { title: 'x' } }]) {
      startable = reply
      requested = []
      mount('operator')
      await waitFor(() => expect(asked()).toBe(true))
      await new Promise((r) => setTimeout(r, 30))
      expect(within(nav()).getByRole('link', { name: 'My Tasks' })).toBeInTheDocument()
      expect(nav().querySelectorAll('a[href^="/start/"]')).toHaveLength(0)
      expect(screen.queryByTestId('nav-startable-truncated')).toBeNull()
      cleanup()
    }
  })

  it('SM6 says so when the server cut the list, in the current language', async () => {
    startable = { status: 200, body: { items: [entry('leave', 'work')], truncated: true } }
    mount('operator')
    const note = await screen.findByTestId('nav-startable-truncated')
    for (const locale of UI_LOCALES) {
      act(() => useUiLocaleStore.getState().setLocaleTransient(locale))
      expect(note).toHaveTextContent(navMessages[locale].startTruncated)
    }
  })

  it('SM7 drops a row that is not a menu entry and keeps the order of the answer', () => {
    const rows = [entry('b', 'work'), { name: 'no-label' }, null, { ...entry('c', 'work'), label: { en: 'c' } }, entry('a/..', 'other')]
    expect(startableNavItems(rows, 'ru', false).map((i) => [i.to, i.label, i.group, i.permission])).toEqual([
      ['/start/b', 'b ru', 'work', 'InstancesStart'],
      ['/start/a%2F..', 'a/.. ru', 'work', 'InstancesStart'],
    ])
    expect(startableNavItems(undefined, 'en', true)).toEqual([])
  })
})

describe('T-3298 the page a start entry opens', () => {
  it('SP1 names the process and shows the way to start it today, in en, ru and kk', async () => {
    mount('operator', '/start/leave.request')
    await screen.findByTestId('start-entry-page')
    for (const locale of UI_LOCALES) {
      act(() => useUiLocaleStore.getState().setLocaleTransient(locale))
      expect(screen.getByRole('heading', { level: 1 })).toHaveTextContent(`leave.request ${locale}`)
      const how = screen.getByTestId('start-entry-how')
      expect(how).toHaveTextContent('leave.request')
      expect(how).toHaveTextContent(navMessages[locale].items['/instances'])
      expect(how).toHaveTextContent(instancesMessages[locale].startInstance)
      expect(how.textContent).not.toMatch(/[{}]/)
      expect(screen.getByRole('link', { name: startEntryMessages[locale].open })).toHaveAttribute('href', '/instances?definitionName=leave.request')
    }
  })

  it('SP2 a listed process that nobody can start now says why and offers no start', async () => {
    mount('operator', '/start/review')
    expect(await screen.findByTestId('start-entry-blocked')).toHaveTextContent(startEntryMessages.en.blocked)
    expect(screen.queryByRole('link', { name: startEntryMessages.en.open })).toBeNull()
  })

  it('SP3 a name the server does not list is the not-found page (no existence answer)', async () => {
    mount('operator', '/start/secret')
    expect(await screen.findByTestId('not-found-page')).toBeInTheDocument()
  })

  it('SP4 a failed read shows the load error with a retry that reads again', async () => {
    startable = { status: 500, body: { title: 'x' } }
    mount('operator', '/start/leave.request')
    const retry = await screen.findByRole('button', { name: 'Retry' })
    startable = { status: 200, body: { items: [entry('leave.request', 'work')], truncated: false } }
    act(() => retry.click())
    expect(await screen.findByTestId('start-entry-page')).toBeInTheDocument()
  })

  it('SP5 the direct URL without InstancesStart is the permission-denied page', async () => {
    mount('taskWorker', '/start/leave.request')
    expect(await screen.findByTestId('permission-denied')).toBeInTheDocument()
    expect(asked()).toBe(false)
  })

  it('SP6 every message has a word in en, ru and kk', () => {
    for (const locale of UI_LOCALES) for (const value of Object.values(startEntryMessages[locale])) expect(value.trim()).not.toBe('')
    for (const key of Object.keys(startEntryMessages.en) as (keyof typeof startEntryMessages.en)[]) {
      expect(startEntryMessages.ru[key], key).not.toBe(startEntryMessages.en[key])
      expect(startEntryMessages.kk[key], key).not.toBe(startEntryMessages.en[key])
    }
  })
})
