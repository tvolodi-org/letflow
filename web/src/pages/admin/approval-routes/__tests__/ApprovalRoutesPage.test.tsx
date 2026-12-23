// @vitest-environment jsdom
/**
 * BP-PLATFORM-39 part C / BP-PLATFORM-40 part 2D page tests (fake window.fetch; real react-query and page).
 * W-P1 list, W-P2 no route, W-P3 role save, W-P5 switch off, W-P6 refusals, W-P7 save disabled,
 * W-P8 several stages (editable), W-P9 orphan, W-P11 empty and load error, 2D stage editing.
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

import ApprovalRoutesPage from '../ApprovalRoutesPage'
import { renderWithAccess } from '@/auth/access/testing'
import type { ApprovalRoute } from '@/api/approvalRoutes'
import { dismissToast, getToastSnapshot } from '@/hooks/useToast'

function route(over: Partial<ApprovalRoute>): ApprovalRoute {
  return { module_id: 'stock', installed: true, stages: [], changed_by: null, changed_by_name: null, changed_at: null, reason: null, ...over }
}
const stage = (who: { role: string } | { user_id: string }, n: number, one = false) => ({ who, how_many: n, one_action: one, distinct_from_earlier: false })

const STOCK = route({ stages: [stage({ role: 'storekeeper' }, 2)], changed_by_name: 'Aigerim Sadykova', changed_at: '2026-12-01T09:30:00Z', reason: 'Two confirm' })
const NONE = route({ module_id: 'assets' })
const ORPHAN = route({ module_id: 'procurement', installed: false, stages: [stage({ role: 'buyer' }, 1)] })
const MULTI = route({ module_id: 'locations', stages: [stage({ role: 'manager' }, 1), stage({ role: 'storekeeper' }, 1)] })
const FIVE = route({ module_id: 'locations', stages: [1, 2, 3, 4, 5].map((k) => stage({ role: `role${k}` }, 1)) })

interface Call { method: string; url: string; body: unknown }
let calls: Call[]
let items: ApprovalRoute[]
let putReply: (() => Response) | null
let getReply: (() => Response) | null
let rolesReply: (() => Response) | null

function json(status: number, body: unknown): Response {
  return new Response(JSON.stringify(body), { status, headers: { 'Content-Type': 'application/json' } })
}

let widthSpy: ReturnType<typeof vi.spyOn> | null = null

beforeEach(() => {
  widthSpy = vi.spyOn(HTMLElement.prototype, 'clientWidth', 'get').mockReturnValue(1400)
  calls = []
  items = [STOCK, NONE]
  putReply = null
  getReply = null
  rolesReply = null
  vi.spyOn(window, 'fetch').mockImplementation(async (input, init) => {
    const url = typeof input === 'string' ? input : (input as Request).url
    const method = (init?.method ?? 'GET').toUpperCase()
    const body = init?.body ? (JSON.parse(init.body as string) as unknown) : undefined
    calls.push({ method, url, body })
    if (url.includes('/identity/roles')) {
      return rolesReply ? rolesReply() : json(200, { items: ['manager', 'storekeeper'].map((name) => ({ id: name, name, is_system: false, permissions: [] })) })
    }
    if (method === 'GET') return getReply ? getReply() : json(200, { items })
    if (putReply) return putReply()
    return json(200, items[0])
  })
})
afterEach(() => {
  widthSpy?.mockRestore()
  for (const e of getToastSnapshot()) dismissToast(e.id)
  cleanup()
  vi.restoreAllMocks()
})

function render(props: Parameters<typeof ApprovalRoutesPage>[0] = {}) {
  const qc = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  return renderWithAccess(
    <QueryClientProvider client={qc}>
      <MemoryRouter>
        <ApprovalRoutesPage {...props} />
      </MemoryRouter>
    </QueryClientProvider>,
    'tenantAdmin',
  )
}
const puts = () => calls.filter((c) => c.method === 'PUT')
async function ready() {
  await screen.findByTestId('approval-route-enabled')
}
/** The role the stage picks, read from the select of its own stage block. */
function roleOf(index: number): string {
  const box = screen.getByTestId(`approval-route-stage-${index}`)
  const select = within(box).getByTestId('approval-route-role').querySelector('select') as HTMLSelectElement
  return select.value
}

describe('W-P1 list', () => {
  it('shows module name, mono id, pill and summary; the first row is selected', async () => {
    render()
    await ready()
    const table = screen.getByRole('table')
    expect(within(table).getByText('Stock')).toBeInTheDocument()
    expect(within(table).getByText('stock')).toBeInTheDocument()
    expect(within(table).getByText('Role storekeeper, 2 to approve')).toBeInTheDocument()
    expect(within(table).getByText("Today's behaviour")).toBeInTheDocument()
    expect(screen.getByTestId('approval-route-facts')).toHaveTextContent('Stock')
  })
})

describe('W-P2 no route', () => {
  it("shows the banner \"No route: today's behaviour\"", async () => {
    render({ initialSelectedKey: 'assets' })
    await screen.findByTestId('approval-route-none')
    expect(screen.getByTestId('approval-route-none')).toHaveTextContent("No route: today's behaviour")
  })
})

describe('W-P3 role save', () => {
  it('sends one PUT with the whole route', async () => {
    render({
      initialSelectedKey: 'stock',
      initialDraft: { enabled: true, stages: [{ role: 'manager', howMany: '3', oneAction: true }], reason: '  Because  ' },
    })
    await ready()
    await waitFor(() => expect(screen.getByTestId('approval-route-save')).toBeEnabled())
    fireEvent.click(screen.getByTestId('approval-route-save'))
    await waitFor(() => expect(puts()).toHaveLength(1))
    expect(puts()[0].url).toContain('/api/v1/approval-routes/stock')
    expect(puts()[0].body).toEqual({
      stages: [{ who: { role: 'manager' }, how_many: 3, one_action: true, distinct_from_earlier: false }],
      reason: 'Because',
    })
    await waitFor(() => expect(getToastSnapshot().length).toBeGreaterThan(0))
  })
})

describe('W-P5 switch off', () => {
  it('sends stages [] with the reason', async () => {
    render({ initialSelectedKey: 'stock', initialDraft: { enabled: false, reason: 'Not needed' } })
    await ready()
    fireEvent.click(await screen.findByTestId('approval-route-save'))
    await waitFor(() => expect(puts()).toHaveLength(1))
    expect(puts()[0].body).toEqual({ stages: [], reason: 'Not needed' })
  })
})

describe('W-P6 refusals', () => {
  async function submitWith(status: number, detail: string) {
    putReply = () => json(status, { status, detail })
    render({
      initialSelectedKey: 'stock',
      initialDraft: { enabled: true, stages: [{ role: 'storekeeper', howMany: '5' }], reason: 'r' },
      submitOnMount: true,
    })
    await ready()
    await waitFor(() => expect(puts()).toHaveLength(1))
  }
  it('not_enough_holders shows under How many', async () => {
    await submitWith(422, 'not_enough_holders')
    expect(await screen.findByText(/Fewer people hold this role/)).toBeInTheDocument()
    expect(screen.queryByTestId('approval-route-save-error')).toBeNull()
  })
  it('unknown_role shows under Role', async () => {
    await submitWith(422, 'unknown_role')
    expect(await screen.findByText(/This role does not exist/)).toBeInTheDocument()
  })
  it('invalid_reason shows under Reason', async () => {
    await submitWith(422, 'invalid_reason')
    expect(await screen.findByText(/Write a reason \(it is kept/)).toBeInTheDocument()
  })
  it('403 and 409 show as a banner and the draft stays', async () => {
    await submitWith(403, 'insufficient permissions')
    expect(await screen.findByTestId('approval-route-save-error')).toHaveTextContent(/do not have the permission/)
    expect(screen.getByTestId('approval-route-how-many')).toHaveValue(5)
    cleanup()
    calls = []
    await submitWith(409, 'concurrent_change')
    expect(await screen.findByTestId('approval-route-save-error')).toHaveTextContent(/at the same time/)
  })
  it('stage_conflict shows the banner and keeps the draft', async () => {
    await submitWith(422, 'stage_conflict')
    const banner = await screen.findByTestId('approval-route-save-error')
    expect(banner).toHaveTextContent(/server refused its shape/)
    // The draft stays: the stage and its number are still there.
    expect(screen.getByTestId('approval-route-stage-0')).toBeInTheDocument()
    expect(screen.getByTestId('approval-route-how-many')).toHaveValue(5)
    expect(screen.getByTestId('approval-route-reason')).toHaveValue('r')
  })
})

describe('W-P7 save disabled', () => {
  it('names what is missing and sends nothing', async () => {
    render({ initialSelectedKey: 'stock', initialDraft: { enabled: true, stages: [{ role: 'storekeeper', howMany: '21' }], reason: '' } })
    await ready()
    expect(screen.getByTestId('approval-route-save')).toBeDisabled()
    expect(screen.getByTestId('approval-route-missing')).toHaveTextContent('How many: a whole number from 1 to 20')
    expect(puts()).toHaveLength(0)
  })
})

describe('W-P8 several stages', () => {
  it('shows every stage and lets them be edited', async () => {
    items = [MULTI]
    render({ initialSelectedKey: 'locations' })
    await screen.findByTestId('approval-route-stage-1')
    expect(screen.queryByTestId('approval-route-multi')).toBeNull()
    expect(screen.getByTestId('approval-route-stages')).toBeInTheDocument()
    expect(within(screen.getByTestId('approval-route-stage-0')).getByTestId('approval-route-how-many')).toBeEnabled()
    expect(screen.getByTestId('approval-route-enabled')).toBeEnabled()
    expect(screen.queryByTestId('approval-route-save')).toBeNull()
    expect(screen.queryByTestId('approval-route-reason')).toBeNull()
  })
})

describe('W-P9 module not installed', () => {
  it('shows the banner, disables the controls, no Save', async () => {
    items = [ORPHAN]
    render({ initialSelectedKey: 'procurement' })
    await screen.findByTestId('approval-route-orphan')
    expect(screen.getByTestId('approval-route-enabled')).toBeDisabled()
    expect(screen.queryByTestId('approval-route-save')).toBeNull()
  })
})

describe('W-P10 roles read fails', () => {
  it('falls back to a text field', async () => {
    rolesReply = () => json(403, { status: 403, detail: 'insufficient permissions' })
    render({ initialSelectedKey: 'stock' })
    await screen.findByTestId('approval-route-role-text')
    expect(screen.getByText(/type the role's exact name/)).toBeInTheDocument()
  })
})

describe('W-P11 empty and load error', () => {
  it('empty list', async () => {
    items = []
    render()
    expect(await screen.findByText('No module is installed')).toBeInTheDocument()
  })
  it('load error shows the retry', async () => {
    getReply = () => json(500, { status: 500, message: 'error' })
    render()
    expect(await screen.findByRole('button', { name: /try again|retry/i })).toBeInTheDocument()
  })
})

describe('2D the stages of a route', () => {
  it('a stored route of two stages is editable, not locked', async () => {
    items = [MULTI]
    render({ initialSelectedKey: 'locations' })
    await screen.findByTestId('approval-route-stage-1')
    expect(screen.getByTestId('approval-route-remove-stage-0')).toBeEnabled()
    expect(screen.getByTestId('approval-route-add-stage')).toBeEnabled()
    // The first stage cannot move up, the last cannot move down.
    expect(screen.getByTestId('approval-route-move-up-0')).toBeDisabled()
    expect(screen.getByTestId('approval-route-move-down-1')).toBeDisabled()
  })
  it('move down swaps two stages and marks the draft dirty', async () => {
    items = [MULTI]
    render({ initialSelectedKey: 'locations' })
    await screen.findByTestId('approval-route-stage-1')
    expect(screen.queryByTestId('approval-route-save')).toBeNull()
    fireEvent.click(screen.getByTestId('approval-route-move-down-0'))
    await screen.findByTestId('approval-route-save')
    expect(roleOf(0)).toBe('storekeeper')
    expect(roleOf(1)).toBe('manager')
  })
  it('add stage is disabled at five stages', async () => {
    items = [FIVE]
    render({ initialSelectedKey: 'locations' })
    await screen.findByTestId('approval-route-stage-4')
    expect(screen.getByTestId('approval-route-add-stage')).toBeDisabled()
  })
  it('add stage adds one stage', async () => {
    items = [MULTI]
    render({ initialSelectedKey: 'locations' })
    await screen.findByTestId('approval-route-stage-1')
    fireEvent.click(screen.getByTestId('approval-route-add-stage'))
    await screen.findByTestId('approval-route-stage-2')
    expect(screen.getByTestId('approval-route-add-stage')).toBeEnabled()
  })
  it('remove stage is disabled when one stage is left', async () => {
    render({ initialSelectedKey: 'stock' })
    await ready()
    expect(screen.getByTestId('approval-route-remove-stage-0')).toBeDisabled()
  })
  it('remove stage drops the stage it names', async () => {
    items = [MULTI]
    render({ initialSelectedKey: 'locations' })
    await screen.findByTestId('approval-route-stage-1')
    fireEvent.click(screen.getByTestId('approval-route-remove-stage-0'))
    await waitFor(() => expect(screen.queryByTestId('approval-route-stage-1')).toBeNull())
    expect(screen.getByTestId('approval-route-stage-0')).toBeInTheDocument()
    expect(roleOf(0)).toBe('storekeeper')
  })
  it('sends every stage in the order shown', async () => {
    items = [MULTI]
    render({ initialSelectedKey: 'locations', initialDraft: { enabled: true, stages: [{ role: 'manager' }, { role: 'storekeeper', howMany: '2' }, { kind: 'user', userId: 'u-1' }], reason: 'r' } })
    await screen.findByTestId('approval-route-stage-2')
    fireEvent.click(screen.getByTestId('approval-route-save'))
    await waitFor(() => expect(puts()).toHaveLength(1))
    expect(puts()[0].body).toEqual({
      stages: [
        { who: { role: 'manager' }, how_many: 1, one_action: false, distinct_from_earlier: false },
        { who: { role: 'storekeeper' }, how_many: 2, one_action: false, distinct_from_earlier: false },
        { who: { user_id: 'u-1' }, how_many: 1, one_action: false, distinct_from_earlier: false },
      ],
      reason: 'r',
    })
  })
})
