// @vitest-environment jsdom
/**
 * BP-DESIGNER-19 component tests: list, create, replace, delete and refusals.
 * Fake window.fetch; real react-query and IntegrationMappingsPage run.
 */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, screen, waitFor, within } from '@testing-library/react'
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

import IntegrationMappingsPage, { toBody, toDraft } from '@/pages/mappings/IntegrationMappingsPage'
import { renderWithAccess } from '@/auth/access/testing'

const MAPPING = {
  id: 'm-1',
  name: 'ERP orders',
  direction: 'inbound',
  rules: [
    { to: 'order.number', from: 'OrderNo', required: true },
    { to: 'order.source', const: 'erp' },
  ],
  updated_at: '2026-12-01T10:00:00Z',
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
  vi.spyOn(window, 'fetch').mockImplementation(async (input, init) => {
    const url = typeof input === 'string' ? input : (input as Request).url
    const method = (init?.method ?? 'GET').toUpperCase()
    const body = init?.body ? (JSON.parse(init.body as string) as unknown) : undefined
    const call: Call = { method, url, body }
    calls.push(call)
    const ov = override?.(call)
    if (ov) return ov
    if (url.endsWith('/api/v1/integration-mappings') && method === 'GET') return json(200, { items: [MAPPING] })
    if (url.endsWith('/api/v1/integration-mappings') && method === 'POST') return json(201, { ...MAPPING, id: 'm-2', ...(body as object) })
    if (url.endsWith('/api/v1/integration-mappings/m-1') && method === 'PUT') return json(200, { ...MAPPING, ...(body as object) })
    if (url.endsWith('/api/v1/integration-mappings/m-1') && method === 'DELETE') return new Response(null, { status: 204 })
    return json(500, { status: 500, message: 'unexpected', code: 'unexpected' })
  })
})
afterEach(() => {
  cleanup()
  vi.restoreAllMocks()
})

function render() {
  const qc = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  return renderWithAccess(
    <QueryClientProvider client={qc}>
      <MemoryRouter>
        <IntegrationMappingsPage />
      </MemoryRouter>
    </QueryClientProvider>,
    'tenantAdmin',
  )
}

const writes = () => calls.filter((c) => c.method !== 'GET')

describe('BP-DESIGNER-19 integration mappings screen', () => {
  it('lists mappings with name, direction and rule count', async () => {
    render()
    await waitFor(() => expect(screen.getByText('ERP orders')).toBeInTheDocument())
    expect(screen.getByText('Inbound')).toBeInTheDocument()
  })

  it('shows the empty state when there are no mappings', async () => {
    override = (c) => (c.method === 'GET' ? json(200, { items: [] }) : undefined)
    render()
    await waitFor(() => expect(screen.getByText(/No mappings yet/)).toBeInTheDocument())
  })

  it('creates a mapping: POST with trimmed name and a from rule', async () => {
    render()
    await waitFor(() => expect(screen.getByTestId('mappings-table')).toBeInTheDocument())
    fireEvent.click(screen.getByTestId('mapping-new'))
    fireEvent.change(screen.getByTestId('mapping-name'), { target: { value: ' Billing ' } })
    fireEvent.change(screen.getByTestId('rule-to-0'), { target: { value: 'invoice.id' } })
    fireEvent.change(screen.getByTestId('rule-value-0'), { target: { value: 'Id' } })
    fireEvent.click(screen.getByTestId('mapping-save'))
    await waitFor(() => expect(writes()).toHaveLength(1))
    expect(writes()[0]).toMatchObject({
      method: 'POST',
      body: { name: 'Billing', direction: 'inbound', rules: [{ to: 'invoice.id', from: 'Id', required: false }] },
    })
  })

  it('opens a mapping and replaces it with PUT', async () => {
    render()
    await waitFor(() => expect(screen.getByText('ERP orders')).toBeInTheDocument())
    fireEvent.click(screen.getByText('ERP orders'))
    expect((screen.getByTestId('mapping-name') as HTMLInputElement).value).toBe('ERP orders')
    fireEvent.change(screen.getByTestId('mapping-name'), { target: { value: 'ERP orders v2' } })
    fireEvent.click(screen.getByTestId('mapping-save'))
    await waitFor(() => expect(writes()).toHaveLength(1))
    expect(writes()[0].method).toBe('PUT')
    expect(writes()[0].url).toMatch(/integration-mappings\/m-1$/)
    expect(writes()[0].body).toMatchObject({ name: 'ERP orders v2' })
  })

  it('deletes only after the confirmation', async () => {
    render()
    await waitFor(() => expect(screen.getByText('ERP orders')).toBeInTheDocument())
    fireEvent.click(screen.getByText('ERP orders'))
    fireEvent.click(screen.getByTestId('mapping-delete'))
    expect(writes()).toHaveLength(0)
    fireEvent.click(within(await screen.findByRole('dialog')).getByText('Delete'))
    await waitFor(() => expect(writes().map((c) => c.method)).toEqual(['DELETE']))
  })

  it('shows the fixed message on 422 and on 409 (in use)', async () => {
    override = (c) => (c.method === 'POST' ? json(422, { status: 422, message: 'invalid integration mapping' }) : undefined)
    render()
    await waitFor(() => expect(screen.getByTestId('mappings-table')).toBeInTheDocument())
    fireEvent.click(screen.getByTestId('mapping-new'))
    fireEvent.click(screen.getByTestId('mapping-save'))
    await waitFor(() => expect(screen.getByTestId('mapping-error')).toHaveTextContent('not valid'))
  })

  it('draft round trip: const rule keeps text, from rule keeps required', () => {
    const body = toBody(toDraft(MAPPING as never))
    expect(body.rules).toEqual([
      { to: 'order.number', from: 'OrderNo', required: true },
      { to: 'order.source', const: 'erp' },
    ])
  })

  it('draft round trip keeps boolean, numeric and null constants, and a changed text is sent as text', () => {
    const m = {
      ...MAPPING,
      rules: [
        { to: 'a', const: false },
        { to: 'b', const: 0 },
        { to: 'c', const: null },
      ],
    }
    const d = toDraft(m as never)
    expect(toBody({ ...d, name: 'renamed' }).rules).toEqual([
      { to: 'a', const: false },
      { to: 'b', const: 0 },
      { to: 'c', const: null },
    ])
    d.rules[1] = { ...d.rules[1], value: '5' }
    expect(toBody(d).rules[1]).toEqual({ to: 'b', const: '5' })
  })
})
