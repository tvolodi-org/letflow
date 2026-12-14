// @vitest-environment jsdom
/** P-02: process metrics page: rows, empty, error, period switch (real client, fetch stubbed). */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, screen, waitFor } from '@testing-library/react'
import { MemoryRouter } from 'react-router-dom'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
vi.mock('@/auth/AuthContext', async (importOriginal) => {
  const actual = await importOriginal<typeof import('@/auth/AuthContext')>()
  return {
    ...actual,
    useAuth: () => ({
      session: { token: 'h.' + btoa(JSON.stringify({ sub: 'a' })) + '.s', display_name: 'Admin', loginSource: 'oidc' as const,
        tenant_slug: null, tenant_display_name: null, tenant_id: 'tenant-1', tenant_type: null },
      isAuthenticated: true, isLoading: false, loginSource: 'oidc' as const,
      login: vi.fn(), logout: vi.fn(), setSession: vi.fn(),
    }),
  }
})

import ProcessMetricsPage, { formatDuration } from '@/pages/admin/ProcessMetricsPage'
import { renderWithAccess } from '@/auth/access/testing'

expect.extend(jestDomMatchers)

const ROW = { process: 'purchase_order', bucket_start: '2026-12-01T00:00:00Z', count: 4, median_seconds: 5400, p90_seconds: 90000 }
let urls: string[]
let status: number
let items: unknown[]

beforeEach(() => {
  urls = []
  status = 200
  items = [ROW]
  vi.stubGlobal('fetch', vi.fn(async (input: RequestInfo | URL) => {
    urls.push(String(input))
    return new Response(JSON.stringify(status === 200 ? { days: 30, bucket: 'day', items } : {}), { status, headers: { 'Content-Type': 'application/json' } })
  }))
})
afterEach(() => { cleanup(); vi.unstubAllGlobals() })

function renderPage() {
  const qc = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  return renderWithAccess(<QueryClientProvider client={qc}><MemoryRouter><ProcessMetricsPage /></MemoryRouter></QueryClientProvider>, 'tenantAdmin')
}

describe('ProcessMetricsPage', () => {
  it('formats durations', () => {
    expect([formatDuration(45), formatDuration(5400), formatDuration(90000)]).toEqual(['45\u00A0s', '1.5\u00A0h', '1\u00A0d'])
    const ru = { units: { s: 'с', min: 'мин', h: 'ч', d: 'сут' }, decimal: ',' }
    expect(formatDuration(5400, ru)).toBe('1,5\u00A0ч')
  })
  it('shows the company administration eyebrow in English (T-4527)', async () => {
    renderPage()
    expect(await screen.findByText('Company administration')).toBeInTheDocument()
    expect(screen.queryByText('Tenant administration')).not.toBeInTheDocument()
  })
  it('lists the process with median and p90', async () => {
    renderPage()
    expect(await screen.findByText('purchase_order')).toBeInTheDocument()
    expect(screen.getByText('1.5 h')).toBeInTheDocument()
    expect(screen.getByText('1 d')).toBeInTheDocument()
    expect(urls[0]).toContain('/api/v1/process-metrics/cycle-time?')
    expect(urls[0]).toContain('days=30')
    expect(urls[0]).toContain('bucket=day')
  })
  it('shows the empty state', async () => {
    items = []
    renderPage()
    expect(await screen.findByText('No process was completed in this period.')).toBeInTheDocument()
  })
  it('shows an error state, not rows', async () => {
    status = 500
    renderPage()
    await waitFor(() => expect(urls.length).toBeGreaterThan(0))
    await waitFor(() => expect(screen.queryByText('purchase_order')).not.toBeInTheDocument())
    expect(screen.queryByText('No process was completed in this period.')).not.toBeInTheDocument()
  })
  it('period switch asks for 90 days by week', async () => {
    renderPage()
    await screen.findByText('purchase_order')
    fireEvent.change(screen.getByRole('combobox'), { target: { value: '90' } })
    await waitFor(() => expect(urls.some((u) => u.includes('days=90') && u.includes('bucket=week'))).toBe(true))
  })
})
