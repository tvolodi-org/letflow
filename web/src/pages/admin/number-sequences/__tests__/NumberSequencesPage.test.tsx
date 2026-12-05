// @vitest-environment jsdom
/**
 * T-3813 page tests. IDs: N-P1 list and example, N-P2 create sends the body, N-P3 client checks send nothing,
 * N-P4 422 error text, N-P5 empty. Fake window.fetch; real react-query and the real page.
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

import NumberSequencesPage from '../NumberSequencesPage'
import { renderWithAccess } from '@/auth/access/testing'
import type { NumberSequenceDefinition } from '@/api/numberSequences'
import { dismissToast, getToastSnapshot } from '@/hooks/useToast'
import { exampleNumber } from '../numberSequencesModel'

const ORD: NumberSequenceDefinition = {
  id: 'd1',
  key: 'sales_order',
  entity_type: 'order',
  prefix: 'ORD',
  padding: 6,
  period: 'year',
  inserted_at: '2026-11-10T09:30:00Z',
}

interface Call {
  method: string
  url: string
  body: unknown
}
let calls: Call[]
let items: NumberSequenceDefinition[]
let postReply: (() => Response) | null

function json(status: number, body: unknown): Response {
  return new Response(JSON.stringify(body), { status, headers: { 'Content-Type': 'application/json' } })
}

beforeEach(() => {
  calls = []
  items = [ORD]
  postReply = null
  vi.spyOn(window, 'fetch').mockImplementation(async (input, init) => {
    const url = typeof input === 'string' ? input : (input as Request).url
    const method = (init?.method ?? 'GET').toUpperCase()
    const body = init?.body ? (JSON.parse(init.body as string) as unknown) : undefined
    calls.push({ method, url, body })
    if (method === 'GET') return json(200, { items })
    if (postReply) return postReply()
    const made = { ...ORD, id: 'd2', ...(body as object) } as NumberSequenceDefinition
    items = [...items, made]
    return json(201, made)
  })
})
afterEach(() => {
  for (const e of getToastSnapshot()) dismissToast(e.id)
  cleanup()
  vi.restoreAllMocks()
})

function render() {
  const qc = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  return renderWithAccess(
    <QueryClientProvider client={qc}>
      <MemoryRouter>
        <NumberSequencesPage />
      </MemoryRouter>
    </QueryClientProvider>,
    'tenantAdmin',
  )
}

const posts = () => calls.filter((c) => c.method === 'POST')

async function openDialog() {
  fireEvent.click(await screen.findByTestId('number-sequence-new'))
  return screen.findByTestId('number-sequence-dialog')
}

function fill(dialog: HTMLElement, v: { key?: string; type?: string; prefix?: string; padding?: string }) {
  const set = (id: string, value?: string) => {
    if (value !== undefined) fireEvent.change(within(dialog).getByTestId(id), { target: { value } })
  }
  set('number-sequence-key', v.key)
  set('number-sequence-entity-type', v.type)
  set('number-sequence-prefix', v.prefix)
  set('number-sequence-padding', v.padding)
}

describe('N-P1 list', () => {
  it('shows the definition with the number it produces', async () => {
    render()
    const table = await screen.findByRole('table')
    expect(await within(table).findByText('sales_order')).toBeInTheDocument()
    expect(within(table).getByText(exampleNumber('ORD', 6, 'year'))).toBeInTheDocument()
    expect(within(table).getByText('Every year')).toBeInTheDocument()
    expect(calls[0]).toMatchObject({ method: 'GET', url: expect.stringContaining('/api/v1/number-sequences') })
  })

  it('exampleNumber follows the server shape for both periods', () => {
    expect(exampleNumber('ORD', 6, 'year', 2026)).toBe('ORD-2026-000001')
    expect(exampleNumber('ORD', 6, 'none')).toBe('ORD-000001')
  })
})

describe('N-P2 create', () => {
  it('posts the five keys, shows the new row and closes the dialog', async () => {
    render()
    const dialog = await openDialog()
    fill(dialog, { key: ' inv ', type: 'invoice', prefix: 'INV', padding: '5' })
    expect(within(dialog).getByTestId('number-sequence-preview')).toHaveTextContent('INV-')
    fireEvent.click(within(dialog).getByRole('button', { name: 'Create' }))
    await waitFor(() => expect(posts()).toHaveLength(1))
    expect(posts()[0].url).toContain('/api/v1/number-sequences')
    expect(posts()[0].body).toEqual({ key: 'inv', entity_type: 'invoice', prefix: 'INV', padding: 5, period: 'year' })
    expect(await screen.findByText('inv')).toBeInTheDocument()
    expect(screen.queryByTestId('number-sequence-dialog')).toBeNull()
  })
})

describe('N-P3 client checks', () => {
  it('an empty key, a bad prefix or a padding of 13 send no POST', async () => {
    render()
    const dialog = await openDialog()
    fill(dialog, { type: 'invoice', prefix: 'IN V', padding: '13' })
    fireEvent.click(within(dialog).getByRole('button', { name: 'Create' }))
    expect(await within(dialog).findByText('Fill in this field')).toBeInTheDocument()
    expect(within(dialog).getByText('The prefix is 1 to 8 letters or digits.')).toBeInTheDocument()
    expect(within(dialog).getByText('Enter a number from 1 to 12.')).toBeInTheDocument()
    expect(posts()).toHaveLength(0)
  })
})

describe('N-P4 server refusal', () => {
  it('a 422 keeps the dialog open with the error text', async () => {
    postReply = () => json(422, { title: 'Unprocessable', detail: 'invalid number sequence definition' })
    render()
    const dialog = await openDialog()
    fill(dialog, { key: 'k', type: 'order', prefix: 'A', padding: '4' })
    fireEvent.click(within(dialog).getByRole('button', { name: 'Create' }))
    expect(await screen.findByText(/already used/)).toBeInTheDocument()
    expect(screen.getByTestId('number-sequence-dialog')).toBeInTheDocument()
  })
})

describe('N-P5 empty', () => {
  it('shows the first-use text with the New button', async () => {
    items = []
    render()
    expect(await screen.findByText('No number sequences yet')).toBeInTheDocument()
    expect(screen.getByTestId('number-sequence-new')).toBeInTheDocument()
  })
})
