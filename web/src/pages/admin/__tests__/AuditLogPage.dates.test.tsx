// @vitest-environment jsdom
/**
 * T-5120 (GUI audit F15): the range of the Audit log is typed in the shared date field — the day in the format
 * of the UI language (DD-MM-YYYY in ru and kk, YYYY-MM-DD in en) — and the screen sends the two instants of
 * the picked days (the server reads `from`/`to` as instants, `lib/letflow/routers/audit.ex`).
 *
 * A day that is not typed yet is not a day: the field says so itself and nothing is asked of the server.
 * A range that runs backwards is refused on the To field, and nothing is asked of the server either.
 */
import { afterEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { screen, cleanup, waitFor, fireEvent } from '@testing-library/react'
import { MemoryRouter } from 'react-router-dom'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'

expect.extend(jestDomMatchers)

const { listCalls, showRow } = vi.hoisted(() => ({
  listCalls: [] as { from?: string; to?: string }[],
  /** Whether the list answers with a row: a test reads the row to see that the page of the list is still there. */
  showRow: { value: false },
}))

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

vi.mock('@/api/audit', async (importOriginal) => {
  const actual = await importOriginal<typeof import('@/api/audit')>()
  return {
    ...actual,
    auditApi: {
      ...actual.auditApi,
      list: vi.fn(async (filters: { from?: string; to?: string }) => {
        listCalls.push({ from: filters.from, to: filters.to })
        // The row names the filter it came for: a test sees WHICH page the list keeps.
        const row = {
          id: filters.from ? 'a-filtered' : 'a-plain',
          occurred_at: '2026-12-01T10:00:00Z',
          actor_id: 'u1',
          actor_display_name: filters.from ? 'Filtered row' : 'Plain row',
          resource_name: 'Row',
          action: 'document.posted',
          resource_type: 'document',
          resource_id: 'doc-7',
        }
        return { items: showRow.value ? [row] : [], next_cursor: null, count: showRow.value ? 1 : 0 }
      }),
    },
  }
})

import AuditLogPage from '@/pages/admin/AuditLogPage'
import { renderWithAccess } from '@/auth/access/testing'
import { useUiLocaleStore } from '@/i18n/uiLocaleStore'
import { auditFromInstant, auditToInstant, auditZone } from '../auditRange'

/** The zone of the company of the test: the default of the platform. */
const ZONE = 'Asia/Almaty'

function stubNetwork() {
  vi.stubGlobal(
    'fetch',
    vi.fn(async (url: string) => {
      const path = String(url).split('?')[0]
      const body = path.endsWith('/api/v1/tenant/settings')
        ? { tenant_id: 'tenant-1', app_name: null, timezone: ZONE }
        : { items: [], next_cursor: null, count: 0 }
      return {
        ok: true,
        status: 200,
        statusText: 'OK',
        json: async () => body,
        text: async () => JSON.stringify(body),
        blob: async () => new Blob([''], { type: 'text/csv' }),
        headers: { get: (k: string) => (k.toLowerCase() === 'content-type' ? 'application/json' : null) },
      }
    }),
  )
}

function renderPage() {
  const qc = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  return renderWithAccess(
    <QueryClientProvider client={qc}>
      <MemoryRouter>
        <AuditLogPage />
      </MemoryRouter>
    </QueryClientProvider>,
    'tenantAdmin',
  )
}

const lastCall = () => listCalls[listCalls.length - 1] ?? {}

afterEach(() => {
  cleanup()
  vi.unstubAllGlobals()
  vi.clearAllMocks()
  listCalls.length = 0
  showRow.value = false
  useUiLocaleStore.getState().reloadFromEnvironment()
})

describe('the two days of the range are typed in the shared date field', () => {
  it('ru: the field shows the day-first format and sends the instant of the day', async () => {
    useUiLocaleStore.getState().setLocaleTransient('ru')
    stubNetwork()
    renderPage()

    const input = (await screen.findByLabelText('С даты', { exact: false, selector: 'input' })) as HTMLInputElement
    expect(input).toHaveAttribute('placeholder', 'ДД-ММ-ГГГГ')

    fireEvent.change(input, { target: { value: '01-12-2026' } })

    await waitFor(() => expect(lastCall().from).toBe('2026-11-30T19:00:00.000Z'))
    expect(input.value).toBe('01-12-2026')
  })

  it('en: the ISO day is accepted and the day-first text is refused with the name of the field', async () => {
    useUiLocaleStore.getState().setLocaleTransient('en')
    stubNetwork()
    renderPage()

    const input = (await screen.findByLabelText('From date', { exact: false, selector: 'input' })) as HTMLInputElement
    expect(input).toHaveAttribute('placeholder', 'YYYY-MM-DD')

    fireEvent.change(input, { target: { value: '2026-12-01' } })
    await waitFor(() => expect(lastCall().from).toBe('2026-11-30T19:00:00.000Z'))

    fireEvent.change(input, { target: { value: '01-12-2026' } })
    // The shared field refuses the day-first text and names the field: the mask reads it year-first, so the
    // month of the text does not exist.
    expect(await screen.findByText(/^From date: /)).toBeInTheDocument()
    expect(lastCall().from).toBe('2026-11-30T19:00:00.000Z')
  })

  it('a day that is not typed yet sends nothing', async () => {
    stubNetwork()
    renderPage()

    const input = (await screen.findByLabelText('From date', { exact: false, selector: 'input' })) as HTMLInputElement
    await waitFor(() => expect(listCalls.length).toBe(1))
    const before = listCalls.length

    fireEvent.change(input, { target: { value: '2026-1' } })

    expect(await screen.findByText('From date: enter a date as YYYY-MM-DD')).toBeInTheDocument()
    await waitFor(() => expect(listCalls.length).toBe(before))
  })

  it('a day that is not typed yet keeps the page the list has', async () => {
    showRow.value = true
    stubNetwork()
    renderPage()

    const input = (await screen.findByLabelText('From date', { exact: false, selector: 'input' })) as HTMLInputElement
    // A day that IS a day: the list asks the server for it and shows the page it gets.
    fireEvent.change(input, { target: { value: '2026-12-01' } })
    await waitFor(() => expect(lastCall().from).toBe('2026-11-30T19:00:00.000Z'))
    expect(await screen.findByText('Filtered row')).toBeInTheDocument()

    // The day is broken again: the list is not emptied and does not go back to an older page either.
    fireEvent.change(input, { target: { value: '2026-1' } })

    expect(await screen.findByText('From date: enter a date as YYYY-MM-DD')).toBeInTheDocument()
    expect(screen.getByText('Filtered row')).toBeInTheDocument()
    expect(screen.queryByText('Plain row')).not.toBeInTheDocument()
  })

  it('a range that runs backwards is refused on the To field and sends nothing', async () => {
    stubNetwork()
    renderPage()

    const from = (await screen.findByLabelText('From date', { exact: false, selector: 'input' })) as HTMLInputElement
    const to = (await screen.findByLabelText('To date', { exact: false, selector: 'input' })) as HTMLInputElement

    fireEvent.change(from, { target: { value: '2026-12-02' } })
    await waitFor(() => expect(lastCall().from).toBe('2026-12-01T19:00:00.000Z'))
    const before = listCalls.length

    fireEvent.change(to, { target: { value: '2026-12-01' } })

    expect(await screen.findByText('To date is before From date')).toBeInTheDocument()
    await waitFor(() => expect(listCalls.length).toBe(before))
  })

  it('a cleared range drops both bounds from the request', async () => {
    stubNetwork()
    renderPage()

    const from = (await screen.findByLabelText('From date', { exact: false, selector: 'input' })) as HTMLInputElement
    const to = (await screen.findByLabelText('To date', { exact: false, selector: 'input' })) as HTMLInputElement

    fireEvent.change(from, { target: { value: '2026-12-01' } })
    fireEvent.change(to, { target: { value: '2026-12-05' } })
    await waitFor(() => expect(lastCall().to).toBe('2026-12-05T18:59:59.999Z'))

    fireEvent.change(from, { target: { value: '' } })
    fireEvent.change(to, { target: { value: '' } })

    await waitFor(() => {
      expect(lastCall().from).toBeUndefined()
      expect(lastCall().to).toBeUndefined()
    })
  })
})

describe('the days of the range become instants of the tenant zone', () => {
  it('the zone is the tenant own one, the platform default when it is not set, and the platform default again when the browser does not know it', () => {
    expect(auditZone('Asia/Almaty')).toBe('Asia/Almaty')
    expect(auditZone('Europe/Moscow')).toBe('Europe/Moscow')
    expect(auditZone(null)).toBe('Asia/Almaty')
    expect(auditZone(undefined)).toBe('Asia/Almaty')
    expect(auditZone('Not/AZone')).toBe('Asia/Almaty')
  })

  it('the From bound is the start of the day and the To bound is its last millisecond', () => {
    expect(auditFromInstant('2026-12-01', 'Asia/Almaty')).toBe('2026-11-30T19:00:00.000Z')
    expect(auditToInstant('2026-12-01', 'Asia/Almaty')).toBe('2026-12-01T18:59:59.999Z')
    expect(auditFromInstant('2026-12-01', 'UTC')).toBe('2026-12-01T00:00:00.000Z')
    expect(auditToInstant('2026-12-31', 'UTC')).toBe('2026-12-31T23:59:59.999Z')
  })
})
