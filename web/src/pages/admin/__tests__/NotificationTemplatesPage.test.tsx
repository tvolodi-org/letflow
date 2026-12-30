// @vitest-environment jsdom
/**
 * BP-TENANT-ADMIN-26 (TA-B9 part 1): list the catalogue keys with their override state, edit and save an
 * override, preview with sample values, remove an override, refuse text shown as one fixed line.
 * Only window.fetch is stubbed (a URL router); the real client and react-query run.
 */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, screen, waitFor } from '@testing-library/react'
import { MemoryRouter } from 'react-router-dom'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'

expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', async (importOriginal) => {
  const actual = await importOriginal<typeof import('@/auth/AuthContext')>()
  return {
    ...actual,
    useAuth: () => ({
      session: {
        token: 'header.' + btoa(JSON.stringify({ sub: 'admin-id' })) + '.sig',
        display_name: 'Admin',
        loginSource: 'oidc' as const,
        tenant_slug: null,
        tenant_display_name: null,
        tenant_id: 'tenant-1',
        tenant_type: null,
      },
      isAuthenticated: true,
      isLoading: false,
      loginSource: 'oidc' as const,
      login: vi.fn(),
      logout: vi.fn(),
      setSession: vi.fn(),
    }),
  }
})

import NotificationTemplatesPage from '@/pages/admin/NotificationTemplatesPage'
import { renderWithAccess } from '@/auth/access/testing'
import { notificationTemplatesMessages } from '../notificationTemplatesMessages'

const BASE = '/api/v1/notification-templates'
const CATALOGUE = {
  items: [
    { template_key: 'task_assigned', placeholders: ['task_name', 'tenant_name'] },
    { template_key: 'exam_result', placeholders: ['exam_title'] },
  ],
}
const STORED = {
  template_key: 'task_assigned',
  locale: 'en',
  subject: 'Mine: {task_name}',
  body: 'Hi {task_name}',
  updated_at: '2026-12-01T00:00:00Z',
}

interface Call {
  method: string
  url: string
  body: unknown
}
let calls: Call[]
let override: ((c: Call) => Response | undefined) | null

function json(status: number, body: unknown): Response {
  return new Response(JSON.stringify(body), { status, headers: { 'Content-Type': 'application/json' } })
}

beforeEach(() => {
  calls = []
  override = null
  vi.stubGlobal(
    'fetch',
    vi.fn(async (input: RequestInfo | URL, init?: RequestInit) => {
      const url = String(input)
      const call: Call = {
        method: init?.method ?? 'GET',
        url,
        body: typeof init?.body === 'string' ? JSON.parse(init.body) : undefined,
      }
      calls.push(call)
      const o = override?.(call)
      if (o) return o
      const path = url.split('?')[0]
      if (call.method === 'GET' && path === `${BASE}/catalogue`) return json(200, CATALOGUE)
      if (call.method === 'GET' && path === BASE) return json(200, { templates: [STORED] })
      if (call.method === 'PUT') return json(200, STORED)
      if (call.method === 'DELETE') return new Response(null, { status: 204 })
      if (call.method === 'POST' && path.endsWith('/preview')) {
        return json(200, { template_key: 'task_assigned', locale: 'en', subject: 'Mine: Pack', body: 'Hi Pack', source: 'tenant' })
      }
      return json(500, {})
    }),
  )
})

afterEach(() => {
  cleanup()
  vi.unstubAllGlobals()
})

function renderPage() {
  const qc = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  return renderWithAccess(
    <QueryClientProvider client={qc}>
      <MemoryRouter>
        <NotificationTemplatesPage />
      </MemoryRouter>
    </QueryClientProvider>,
    'tenantAdmin',
  )
}

describe('BP-TENANT-ADMIN-26 notification templates page', () => {
  it('lists the catalogue keys and marks the customised one; loads the stored text', async () => {
    renderPage()
    const first = await screen.findByTestId('template-key-task_assigned')
    expect(first.textContent).toContain('Customised')
    expect(screen.getByTestId('template-key-exam_result').textContent).toContain('Platform default')
    await waitFor(() => expect((screen.getByTestId('template-subject') as HTMLInputElement).value).toBe('Mine: {task_name}'))
    expect(screen.getByTestId('template-placeholders').textContent).toContain('{tenant_name}')
    expect(screen.getByTestId('template-remove')).toBeInTheDocument()
  })

  it('saves an edited override with the locale, subject and body, then refetches the list', async () => {
    renderPage()
    await waitFor(() => expect((screen.getByTestId('template-subject') as HTMLInputElement).value).toBe('Mine: {task_name}'))
    fireEvent.change(screen.getByTestId('template-subject'), { target: { value: 'New {task_name}' } })
    fireEvent.click(screen.getByTestId('template-save'))
    await screen.findByTestId('template-note')
    const put = calls.find((c) => c.method === 'PUT')
    expect(put?.url).toBe(`${BASE}/task_assigned`)
    expect(put?.body).toEqual({ locale: 'en', subject: 'New {task_name}', body: 'Hi {task_name}' })
    await waitFor(() => expect(calls.filter((c) => c.method === 'GET' && c.url === BASE).length).toBe(2))
  })

  it('previews with the sample values and shows the rendered text', async () => {
    renderPage()
    const v = await screen.findByTestId('preview-value-task_name')
    fireEvent.change(v, { target: { value: 'Pack' } })
    fireEvent.click(screen.getByTestId('template-preview'))
    expect((await screen.findByTestId('template-preview-subject')).textContent).toBe('Mine: Pack')
    const post = calls.find((c) => c.method === 'POST')
    expect(post?.url).toBe(`${BASE}/task_assigned/preview`)
    expect(post?.body).toMatchObject({ locale: 'en', values: { task_name: 'Pack' } })
  })

  it('removes the override of the chosen language only', async () => {
    renderPage()
    fireEvent.click(await screen.findByTestId('template-remove'))
    await screen.findByTestId('template-note')
    const del = calls.find((c) => c.method === 'DELETE')
    expect(del?.url).toBe(`${BASE}/task_assigned?locale=en`)
  })

  it('a refused save shows one fixed line and never the server text', async () => {
    override = (c) =>
      c.method === 'PUT' ? json(422, { title: 'body uses a placeholder SECRET-ECHO', status: 422 }) : undefined
    renderPage()
    fireEvent.click(await screen.findByTestId('template-save'))
    const err = await screen.findByTestId('template-error')
    expect(err.textContent).not.toContain('SECRET-ECHO')
  })

  it('shows no remove button for a language without an override', async () => {
    renderPage()
    await screen.findByTestId('template-remove')
    // T-5433: the chooser of the language is the shared choice field; its label is the word of the screen.
    const localeField = screen.getByLabelText(notificationTemplatesMessages.en.locale) as HTMLSelectElement
    fireEvent.change(localeField, { target: { value: 'ru' } })
    await waitFor(() => expect(screen.queryByTestId('template-remove')).toBeNull())
    expect((screen.getByTestId('template-subject') as HTMLInputElement).value).toBe('')
  })
})
