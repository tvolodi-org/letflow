// @vitest-environment jsdom
/**
 * BP-DESIGNER-20 page tests. IDs: SJ-1 list, SJ-2 create body, SJ-3 edit PATCH (no key), SJ-4 enable/disable,
 * SJ-5 flag off (404) shows "off", SJ-6 validation blocks the write, SJ-7 write refusal shown, SJ-8 ru.
 * Fake window.fetch; real react-query and the real page.
 */
import { localToUtcIso, utcIsoToLocal } from '../scheduledJobsTime'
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

import ScheduledJobsPage, { parseVariables, writeErrorKey } from '../ScheduledJobsPage'
import { renderWithAccess } from '@/auth/access/testing'
import { useUiLocaleStore } from '@/i18n/uiLocaleStore'
import type { ScheduledJob } from '@/api/scheduledJobs'
import { dismissToast, getToastSnapshot } from '@/hooks/useToast'

function job(over: Partial<ScheduledJob> = {}): ScheduledJob {
  return {
    id: 'job-1',
    key: 'monthly_pm',
    title: 'Monthly maintenance',
    definition_name: 'maintenance_plan',
    variables: { site: 'A' },
    scope_node_id: null,
    interval_minutes: 10080,
    anchor_at: '2026-12-01T06:00:00.000000Z',
    enabled: true,
    next_run_at: '2026-12-31T06:00:00Z',
    last_run_at: null,
    last_outcome: null,
    consecutive_failures: 0,
    ...over,
  }
}

interface Call {
  method: string
  url: string
  body: unknown
}
let calls: Call[]
let items: ScheduledJob[]
let getStatus: number
let writeReply: (() => Response) | null

const json = (status: number, body: unknown) =>
  new Response(JSON.stringify(body), { status, headers: { 'Content-Type': 'application/json' } })

beforeEach(() => {
  vi.spyOn(HTMLElement.prototype, 'clientWidth', 'get').mockReturnValue(1400)
  calls = []
  items = [job(), job({ id: 'job-2', key: 'weekly', title: 'Weekly check', enabled: false, next_run_at: null })]
  getStatus = 200
  writeReply = null
  vi.spyOn(window, 'fetch').mockImplementation(async (input, init) => {
    const url = typeof input === 'string' ? input : (input as Request).url
    const method = (init?.method ?? 'GET').toUpperCase()
    calls.push({ method, url, body: init?.body ? (JSON.parse(init.body as string) as unknown) : undefined })
    if (method === 'GET') return getStatus === 200 ? json(200, { items }) : json(getStatus, { title: 'Not Found' })
    return writeReply ? writeReply() : json(200, items[0])
  })
})
afterEach(() => {
  for (const e of getToastSnapshot()) dismissToast(e.id)
  cleanup()
  vi.restoreAllMocks()
  useUiLocaleStore.getState().setLocale?.('en')
})

function render() {
  const qc = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  return renderWithAccess(
    <QueryClientProvider client={qc}>
      <MemoryRouter>
        <ScheduledJobsPage />
      </MemoryRouter>
    </QueryClientProvider>,
    'tenantAdmin',
  )
}
const writes = () => calls.filter((c) => c.method !== 'GET')
const type = (id: string, value: string) => fireEvent.change(screen.getByTestId(id), { target: { value } })

describe('SJ-1 list', () => {
  it('shows title, key, interval and On / Off; the first job opens', async () => {
    render()
    await screen.findByTestId('scheduled-job-form')
    expect(screen.getByText('Weekly check')).toBeInTheDocument()
    expect(screen.getAllByText('On').length).toBeGreaterThan(0)
    expect(screen.getAllByText('Off').length).toBeGreaterThan(0)
    expect(screen.getByTestId('scheduled-job-facts')).toHaveTextContent('maintenance_plan')
  })
})

describe('SJ-2 create', () => {
  it('posts key, process, interval, the tenant-zone first run as a UTC instant and the parsed variables', async () => {
    render()
    await screen.findByTestId('scheduled-job-form')
    fireEvent.click(screen.getByTestId('scheduled-job-new'))
    await waitFor(() => expect(screen.getByTestId('scheduled-job-key')).toBeInTheDocument())
    type('scheduled-job-key', 'nightly')
    type('scheduled-job-definition', 'cleanup')
    type('scheduled-job-title', 'Nightly cleanup')
    type('scheduled-job-interval', '1440')
    type('scheduled-job-variables', '{"a": 1}')
    const anchor = screen.getByTestId('scheduled-job-anchor') as HTMLElement
    // The date and time inputs sit under the field; fill them by their placeholders in en.
    const inputs = anchor.querySelectorAll('input')
    fireEvent.change(inputs[0], { target: { value: '2026-12-10' } })
    fireEvent.change(inputs[1], { target: { value: '11:30' } })
    fireEvent.click(screen.getByTestId('scheduled-job-save'))
    await waitFor(() => expect(writes()).toHaveLength(1))
    expect(writes()[0].method).toBe('POST')
    expect(writes()[0].body).toEqual({
      key: 'nightly',
      title: 'Nightly cleanup',
      definition_name: 'cleanup',
      interval_minutes: 1440,
      anchor_at: '2026-12-10T06:30:00Z',
      variables: { a: 1 },
    })
  })
})

describe('SJ-3 edit', () => {
  it('PATCHes the job without key or process', async () => {
    render()
    await screen.findByTestId('scheduled-job-form')
    type('scheduled-job-title', 'Renamed')
    fireEvent.click(screen.getByTestId('scheduled-job-save'))
    await waitFor(() => expect(writes()).toHaveLength(1))
    expect(writes()[0].method).toBe('PATCH')
    expect(writes()[0].url).toContain('/api/v1/scheduled-jobs/job-1')
    const body = writes()[0].body as Record<string, unknown>
    expect(body.title).toBe('Renamed')
    expect(body).not.toHaveProperty('key')
    expect(body).not.toHaveProperty('definition_name')
  })
  it('a title-only save keeps the exact stored anchor (seconds and microseconds)', async () => {
    items = [job({ anchor_at: '2026-12-01T06:00:37.123456Z' })]
    render()
    await screen.findByTestId('scheduled-job-form')
    type('scheduled-job-title', 'Renamed')
    fireEvent.click(screen.getByTestId('scheduled-job-save'))
    await waitFor(() => expect(writes()).toHaveLength(1))
    expect((writes()[0].body as Record<string, unknown>).anchor_at).toBe('2026-12-01T06:00:37.123456Z')
  })
  it.each([['4', 0], ['10081', 0], ['5', 1], ['10080', 1]])('interval %s sends %i request(s)', async (v, n) => {
    render()
    await screen.findByTestId('scheduled-job-form')
    type('scheduled-job-title', 'T')
    type('scheduled-job-interval', v)
    fireEvent.click(screen.getByTestId('scheduled-job-save'))
    if (n) await waitFor(() => expect(writes()).toHaveLength(1))
    else {
      expect(await screen.findByText(/from 5 to 10080/)).toBeInTheDocument()
      expect(writes()).toHaveLength(0)
    }
  })
})

describe('SJ-4 enable and disable', () => {
  it('an on job offers Switch off and posts /disable', async () => {
    render()
    fireEvent.click(await screen.findByTestId('scheduled-job-toggle'))
    await waitFor(() => expect(writes()).toHaveLength(1))
    expect(writes()[0].url).toMatch(/\/job-1\/disable$/)
  })
  it('an off job offers Switch on and posts /enable', async () => {
    items = [job({ enabled: false })]
    render()
    const btn = await screen.findByTestId('scheduled-job-toggle')
    expect(btn).toHaveTextContent('Switch on')
    fireEvent.click(btn)
    await waitFor(() => expect(writes()).toHaveLength(1))
    expect(writes()[0].url).toMatch(/\/job-1\/enable$/)
  })
})

describe('SJ-5 flag off', () => {
  it('a 404 list shows the off notice and no New button', async () => {
    getStatus = 404
    render()
    expect(await screen.findByTestId('scheduled-jobs-off')).toBeInTheDocument()
    expect(screen.queryByTestId('scheduled-job-new')).toBeNull()
  })
})

describe('SJ-6 validation', () => {
  it('refuses an interval of 0 and bad variables without a request', async () => {
    render()
    await screen.findByTestId('scheduled-job-form')
    type('scheduled-job-interval', '0')
    type('scheduled-job-variables', '[1]')
    fireEvent.click(screen.getByTestId('scheduled-job-save'))
    expect(await screen.findByText(/whole number of minutes/)).toBeInTheDocument()
    expect(screen.getByText(/JSON object, for example/)).toBeInTheDocument()
    expect(writes()).toHaveLength(0)
  })
  it('parseVariables: empty is {}, array / scalar / bad JSON are refused', () => {
    expect(parseVariables('')).toEqual({})
    expect(parseVariables('{"a":1}')).toEqual({ a: 1 })
    expect(parseVariables('[1]')).toBeNull()
    expect(parseVariables('3')).toBeNull()
    expect(parseVariables('{')).toBeNull()
  })
})

describe('SJ-7 refusal', () => {
  it('shows the server refusal in the form', async () => {
    writeReply = () => json(403, { title: 'Forbidden', detail: 'api_token_not_allowed' })
    render()
    fireEvent.click(await screen.findByTestId('scheduled-job-save'))
    expect(await screen.findByTestId('scheduled-job-error')).toHaveTextContent(/Sign in as a person/)
  })
  it('writeErrorKey maps codes, a bare 403 and the rest', () => {
    expect(writeErrorKey({ status: 422, details: { detail: 'invalid_scope_node' } })).toBe('scheduledJobs.error.invalid_scope_node')
    expect(writeErrorKey({ status: 403 })).toBe('scheduledJobs.error.forbidden')
    expect(writeErrorKey({ status: 500 })).toBe('scheduledJobs.error.generic')
  })
})

describe('SJ-8 ru', () => {
  it('renders the Russian title', async () => {
    useUiLocaleStore.getState().setLocale?.('ru')
    render()
    expect(await screen.findByText('Задания по расписанию')).toBeInTheDocument()
  })
})

describe('SJ-8 tenant zone', () => {
  it('converts the first run between the tenant zone and UTC both ways', () => {
    expect(localToUtcIso('2026-12-10T11:30')).toBe('2026-12-10T06:30:00Z')
    expect(utcIsoToLocal('2026-12-10T06:30:00Z')).toBe('2026-12-10T11:30')
    expect(localToUtcIso('')).toBeNull()
    expect(utcIsoToLocal('nope')).toBe('')
  })
})
