// @vitest-environment jsdom
/**
 * T-5433: the Notification templates page uses the shared header and fields and opens in the language of the
 * person (GUI audit of 29 Dec, F13 and G5, company administration slice 3): a language without the company's
 * own text says so and offers the languages that have one, and a change of the language with text that is not
 * saved asks first.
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
import { useUiLocaleStore } from '@/i18n/uiLocaleStore'
import { notificationTemplateNames, notificationTemplatesMessages } from '../notificationTemplatesMessages'

const BASE = '/api/v1/notification-templates'
const CATALOGUE = {
  items: [
    { template_key: 'task_assigned', placeholders: ['task_name', 'tenant_name'] },
    { template_key: 'exam_result', placeholders: ['exam_title'] },
    // A key of a later version of the registry: the message file does not name it.
    { template_key: 'later_key', placeholders: [] },
  ],
}
/** The company has its own text in English only. */
const STORED = [
  { template_key: 'task_assigned', locale: 'en', subject: 'Mine: {task_name}', body: 'Hi {task_name}', updated_at: '2026-12-01T00:00:00Z' },
]

interface Call {
  method: string
  url: string
  body: unknown
}
let calls: Call[]

function json(status: number, body: unknown): Response {
  return new Response(JSON.stringify(body), { status, headers: { 'Content-Type': 'application/json' } })
}

beforeEach(() => {
  calls = []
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
      const path = url.split('?')[0]
      if (call.method === 'GET' && path === `${BASE}/catalogue`) return json(200, CATALOGUE)
      if (call.method === 'GET' && path === BASE) return json(200, { templates: STORED })
      if (call.method === 'PUT') return json(200, STORED[0])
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
  useUiLocaleStore.getState().setLocaleTransient('en')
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

/** The chooser of the language. Its label is the word of the UI language. */
const localeSelect = (locale: 'en' | 'ru' | 'kk' = 'en') =>
  screen.getByLabelText(notificationTemplatesMessages[locale].locale) as HTMLSelectElement

describe('T-5433 the notification templates page', () => {
  it('uses the shared page header and the shared fields', async () => {
    renderPage()
    const m = notificationTemplatesMessages.en
    expect(screen.getByTestId('page-header')).toHaveTextContent(m.title)
    await screen.findByTestId('template-key-task_assigned')
    expect(localeSelect().closest('.lf-field')).not.toBeNull()
    expect(screen.getByTestId('template-subject').closest('.lf-field')).not.toBeNull()
    expect(screen.getByTestId('template-body').closest('.lf-field')).not.toBeNull()
  })

  it('opens in the language of the person', async () => {
    useUiLocaleStore.getState().setLocaleTransient('ru')
    renderPage()
    const m = notificationTemplatesMessages.ru
    await screen.findByTestId('template-key-task_assigned')
    expect(localeSelect('ru').value).toBe('ru')
    // The text of the company is in English only: the page says so in Russian.
    expect(screen.getByTestId('template-no-text')).toHaveTextContent(m.noText)
  })

  it('a language without the company text offers the languages that have one', async () => {
    useUiLocaleStore.getState().setLocaleTransient('ru')
    renderPage()
    const m = notificationTemplatesMessages.ru
    await screen.findByTestId('template-key-task_assigned')
    // The button of the language that has text: English - named as the screen names it
    // (the catalogue of the screen writes the name of every language in its own language).
    const english = screen.getByRole('button', { name: m.localeEn })
    expect(english).toBeInTheDocument()
    fireEvent.click(english)
    await waitFor(() => expect(localeSelect('ru').value).toBe('en'))
    expect(screen.getByTestId('template-subject')).toHaveValue('Mine: {task_name}')
    expect(screen.queryByTestId('template-no-text')).toBeNull()
    expect(m.languagesWithText).not.toBe('')
  })

  it('a change of the language with unsaved text asks first', async () => {
    renderPage()
    const m = notificationTemplatesMessages.en
    await screen.findByTestId('template-key-task_assigned')
    fireEvent.change(screen.getByTestId('template-subject'), { target: { value: 'My own text' } })
    fireEvent.change(localeSelect(), { target: { value: 'ru' } })
    const dialog = await screen.findByRole('dialog')
    expect(dialog).toHaveClass('lf-dialog')
    expect(dialog).toHaveTextContent(m.unsavedText)
    // The language has not changed: the person has not answered yet.
    expect(localeSelect().value).toBe('en')
    // Keeping the editing keeps the text and the language.
    fireEvent.click(screen.getByRole('button', { name: m.keepEditing }))
    await waitFor(() => expect(screen.queryByRole('dialog')).toBeNull())
    expect(localeSelect().value).toBe('en')
    expect(screen.getByTestId('template-subject')).toHaveValue('My own text')
    // Changing the language asks again and then changes it.
    fireEvent.change(localeSelect(), { target: { value: 'ru' } })
    await screen.findByRole('dialog')
    fireEvent.click(screen.getByRole('button', { name: m.changeLanguage }))
    await waitFor(() => expect(localeSelect().value).toBe('ru'))
    expect(screen.getByTestId('template-subject')).toHaveValue('')
  })

  it('a saved text is sent in the language of the person', async () => {
    useUiLocaleStore.getState().setLocaleTransient('ru')
    renderPage()
    await screen.findByTestId('template-key-task_assigned')
    fireEvent.change(screen.getByTestId('template-subject'), { target: { value: 'Мой текст' } })
    fireEvent.click(screen.getByTestId('template-save'))
    await screen.findByTestId('template-note')
    const put = calls.find((c) => c.method === 'PUT')
    expect(put?.body).toMatchObject({ locale: 'ru', subject: 'Мой текст' })
  })
  it('the list shows names, not codes (T-5433)', async () => {
    renderPage()
    const row = await screen.findByTestId('template-key-task_assigned')
    expect(row).toHaveTextContent(notificationTemplateNames.en.task_assigned)
    expect(row).not.toHaveTextContent('task_assigned')
    // A key the message file does not name shows its code.
    expect(await screen.findByTestId('template-key-later_key')).toHaveTextContent('later_key')
  })

  it('the chooser is a list with the chosen row marked, and Save is the only filled button (T-5433)', async () => {
    renderPage()
    const m = notificationTemplatesMessages.en
    const chosen = await screen.findByTestId('template-key-task_assigned')
    const other = screen.getByTestId('template-key-exam_result')
    // The chosen row looks as in the other list-and-detail screens: the shared selected row.
    expect(chosen).toHaveClass('is-selected')
    expect(other).not.toHaveClass('is-selected')
    // The editor stands on the card surface.
    expect(screen.getByTestId('template-editor')).toHaveClass('lf-card')
    // Save is the only filled button of the page.
    const filled = Array.from(document.querySelectorAll('.lf-btn--primary')).map((b) => b.textContent)
    expect(filled).toEqual([m.save])
  })

  it('the Russian wording of the missing text starts with the words of the design (T-5433)', () => {
    expect(notificationTemplatesMessages.ru.noText).toMatch(/^На этом языке нет текста компании/)
  })
})
