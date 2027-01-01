// @vitest-environment jsdom
/**
 * SR-13 (T-4481) — the task list screen: the status filter, the sortable column view and the me / group / all
 * filters. The backend owns the list (T-4480): the screen sends the narrowing and the order and shows what the
 * server answered — it does not narrow the page it has loaded itself.
 *
 * Only window.fetch is faked (the pattern of TaskInboxPage.gateb.test.tsx): the real api client, tasksApi and
 * the hooks run. Invented data only.
 */
import { describe, it, expect, vi, beforeEach, afterEach } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { screen, cleanup, waitFor } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import { MemoryRouter, useLocation } from 'react-router-dom'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { renderWithAccess } from '@/auth/access/testing'
import { accessState } from '@/auth/access/fixtures'
import { TASK_MESSAGES } from '@/pages/tasks/taskMessages'

expect.extend(jestDomMatchers)

const ME = '11111111-2222-4333-8444-555555555555'
const T_MINE = 'cccccccc-0000-4000-8000-000000000001'
const T_GROUP = 'cccccccc-0000-4000-8000-000000000002'
const T_DONE = 'cccccccc-0000-4000-8000-000000000003'
const I_MINE = 'aaaaaaaa-bbbb-4ccc-8ddd-000000000001'
const I_GROUP = 'aaaaaaaa-bbbb-4ccc-8ddd-000000000002'
const I_DONE = 'aaaaaaaa-bbbb-4ccc-8ddd-000000000003'
const D_MINE = 'dddddddd-1111-4222-8333-000000000001'
const ORG = 'bbbbbbbb-1111-4222-8333-000000000001'
const LOC = 'bbbbbbbb-1111-4222-8333-000000000002'
const ITEM = 'bbbbbbbb-1111-4222-8333-000000000003'
const UOM = 'bbbbbbbb-1111-4222-8333-000000000004'

vi.mock('@/auth/AuthContext', async (importOriginal) => {
  const actual = await importOriginal<typeof import('@/auth/AuthContext')>()
  return {
    ...actual,
    useAuth: () => ({
      session: {
        token: 'h.' + btoa(JSON.stringify({ sub: ME })) + '.s',
        display_name: 'Marco',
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

import TaskInboxPage from '@/pages/tasks/TaskInboxPage'

interface Task {
  id: string
  instance_id: string
  node_name: string
  status: string
  assignee_type?: string
  assignee_ref?: string
  created_at: string
  process_code?: string
  issuer_name?: string
}

const ALL: Task[] = [
  {
    id: T_MINE,
    instance_id: I_MINE,
    node_name: 'post',
    status: 'PENDING',
    assignee_type: 'USER',
    assignee_ref: ME,
    created_at: '2026-12-10T08:00:00Z',
    process_code: 'stock-issue',
    issuer_name: 'Anna Issuer',
  },
  {
    id: T_GROUP,
    instance_id: I_GROUP,
    node_name: 'approve',
    status: 'PENDING',
    assignee_type: 'ROLE',
    assignee_ref: 'stock_keeper',
    created_at: '2026-12-11T08:00:00Z',
    process_code: 'stock-issue',
    issuer_name: 'Bek Issuer',
  },
  {
    id: T_DONE,
    instance_id: I_DONE,
    node_name: 'post',
    status: 'COMPLETED',
    assignee_type: 'USER',
    assignee_ref: ME,
    created_at: '2026-12-09T08:00:00Z',
    process_code: 'stock-issue',
    issuer_name: 'Anna Issuer',
  },
]

let calls: string[] = []

function reply(status: number, body: unknown) {
  return {
    ok: status < 400,
    status,
    statusText: String(status),
    json: async () => body,
    text: async () => JSON.stringify(body),
    headers: { get: () => null },
  }
}

const doc = {
  id: D_MINE,
  kind: 'issue',
  state: 'draft',
  number: 'ISS-2026-0001',
  org_unit_id: ORG,
  location_id: LOC,
  event_time: '2026-12-09T08:00:00Z',
  lines: [{ line_no: 1, catalog_item_id: ITEM, catalog_uom_id: UOM, catalog_lot_id: null, quantity: '2.000000000' }],
}
const MASTER: Record<string, Record<string, unknown>> = {
  [ORG]: { code: 'WH-1', name: 'Warehouse team' },
  [LOC]: { code: 'A-01', name: 'Rack A' },
  [ITEM]: { code: 'LAP-01', name: 'Laptop' },
  [UOM]: { code: 'pcs' },
}

/** The server narrows and orders the list (T-4480); the fake answers what the request asked for. */
function inboxAnswer(params: URLSearchParams): Task[] {
  const filter = params.get('filter')
  const status = params.get('status')
  let items: Task[]
  if (filter === 'group') items = ALL.filter((t) => t.assignee_type === 'ROLE')
  else if (filter === 'me') items = ALL.filter((t) => t.assignee_ref === ME)
  else items = ALL
  if (status) items = items.filter((t) => t.status === status)
  return items
}

beforeEach(() => {
  calls = []
  vi.stubGlobal(
    'fetch',
    vi.fn(async (url: string, init?: RequestInit) => {
      const method = init?.method ?? 'GET'
      const full = String(url)
      const path = full.split('?')[0].replace(/^.*\/api\/v1/, '/api/v1')
      const query = new URLSearchParams(full.includes('?') ? full.slice(full.indexOf('?') + 1) : '')
      calls.push(`${method} ${path}${query.toString() ? `?${query}` : ''}`)
      if (method === 'GET' && path === '/api/v1/tasks/inbox') {
        const items = inboxAnswer(query)
        return reply(200, { items, next_cursor: null, count: items.length })
      }
      let m = path.match(/^\/api\/v1\/instances\/([^/]+)(\/history)?$/)
      if (m) {
        if (m[2]) return reply(200, [{ actor_id: ME, actor_label: 'gate-b6-admin' }])
        return reply(200, { id: m[1], variables: { document_id: D_MINE, document_type: 'stock_issue' } })
      }
      m = path.match(/^\/api\/v1\/modules\/stock\/documents\/([^/]+)$/)
      if (m) return reply(200, doc)
      if (path === '/api/v1/entities/query') {
        const b = JSON.parse(String(init?.body)) as { filters: { value: string[] }[] }
        const ids = b.filters[0].value
        return reply(200, {
          items: ids
            .filter((id) => MASTER[id])
            .map((id) => ({ record_id: id, entity_type: 'x', field_values: MASTER[id], deleted: false })),
          next_cursor: null,
        })
      }
      return reply(200, { items: [], next_cursor: null, count: 0 })
    }),
  )
})

afterEach(() => {
  cleanup()
  vi.unstubAllGlobals()
})

/** The status filter of the screen: the shared `Select` carries the testid on its field, the control is the
 *  labelled select inside it. */
function statusFilter(): HTMLSelectElement {
  return screen.getByLabelText(TASK_MESSAGES.en.statusFilter) as HTMLSelectElement
}

function LocationProbe() {
  const location = useLocation()
  return <div data-testid="location-search">{location.search}</div>
}

function renderPage(entry = '/tasks?filter=me') {
  const qc = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  return renderWithAccess(
    <QueryClientProvider client={qc}>
      <MemoryRouter initialEntries={[entry]}>
        <TaskInboxPage />
        <LocationProbe />
      </MemoryRouter>
    </QueryClientProvider>,
    accessState('tenantAdmin', ME),
  )
}

/** The request the screen made to the task list. */
function inboxCalls(): string[] {
  return calls.filter((c) => c.startsWith('GET /api/v1/tasks/inbox'))
}

describe('SR-13 (T-4481): the status filter of the task list', () => {
  it('asks the server for the status and shows what the server answered', async () => {
    const user = userEvent.setup()
    renderPage()
    await waitFor(() => expect(screen.getAllByTestId('task-row').length).toBeGreaterThan(0))

    await user.selectOptions(statusFilter(), 'COMPLETED')

    await waitFor(() => expect(inboxCalls().some((c) => c.includes('status=COMPLETED'))).toBe(true))
    // The list is the answer of the server: the completed task of the "me" view is in it.
    await waitFor(() => expect(screen.getByTestId('task-row')).toBeInTheDocument())
    expect(screen.getAllByTestId('task-row')).toHaveLength(1)
    expect(screen.getByTestId('task-status')).toHaveTextContent(/completed/i)
  })

  it('keeps the status in the URL', async () => {
    const user = userEvent.setup()
    renderPage()
    await waitFor(() => expect(screen.getAllByTestId('task-row').length).toBeGreaterThan(0))

    await user.selectOptions(statusFilter(), 'PENDING')
    await waitFor(() => expect(screen.getByTestId('location-search')).toHaveTextContent('status=PENDING'))
  })
})

describe('SR-13 (T-4481): the me / group / all filters change the list', () => {
  it('asks the server for the view and shows the answer of the server', async () => {
    const user = userEvent.setup()
    renderPage('/tasks?filter=me')
    await waitFor(() => expect(screen.getAllByTestId('task-row').length).toBeGreaterThan(0))
    expect(inboxCalls().some((c) => c.includes('filter=me'))).toBe(true)

    await user.click(screen.getByTestId('task-filter-group'))

    await waitFor(() => expect(inboxCalls().some((c) => c.includes('filter=group'))).toBe(true))
    // The group view holds the task of the role, not the ones of the caller.
    await waitFor(() => expect(screen.getAllByTestId('task-row')).toHaveLength(1))
    expect(screen.getByTestId('task-row').getAttribute('data-task-id')).toBe(T_GROUP)
  })

  it('shows a task of the server that the old client-side filter would have hidden', async () => {
    renderPage('/tasks?filter=me')
    // The completed task of the caller: the old client-side filter dropped every task that was not pending.
    await waitFor(() => expect(screen.getAllByTestId('task-row')).toHaveLength(2))
    expect(screen.getAllByTestId('task-row').map((r) => r.getAttribute('data-task-id'))).toContain(T_DONE)
  })

  it('keeps the view in the URL', async () => {
    const user = userEvent.setup()
    renderPage('/tasks?filter=me')
    await waitFor(() => expect(screen.getAllByTestId('task-row').length).toBeGreaterThan(0))

    await user.click(screen.getByTestId('task-filter-all-tasks'))
    await waitFor(() => expect(screen.getByTestId('location-search')).toHaveTextContent('filter=all'))
  })
})

describe('SR-13 (T-4481): the column view of the task list', () => {
  it('shows the created at (date and time), the status, the issuer, the assignee, the process code and the instance', async () => {
    renderPage('/tasks?filter=me')
    await waitFor(() => expect(screen.getAllByTestId('task-row').length).toBeGreaterThan(0))

    // The date AND the time of the created at.
    const created = screen.getAllByTestId('task-created-at')[0].textContent ?? ''
    expect(created).toMatch(/\d{1,2}:\d{2}/)
    expect(created).not.toBe('')
    expect(screen.getAllByTestId('task-status').length).toBeGreaterThan(0)
    expect(screen.getAllByTestId('task-issuer')[0]).toHaveTextContent('Anna Issuer')
    // T-5435: the cell does not repeat the label of the column.
    expect(screen.getAllByTestId('task-issuer')[0].textContent).toBe('Anna Issuer')
    expect(screen.getAllByTestId('task-assignee').length).toBeGreaterThan(0)
    expect(screen.getAllByTestId('task-process-code')[0]).toHaveTextContent('stock-issue')
    // T-5435: the list shows no instance id.
    expect(screen.queryAllByTestId('task-bp-instance').length).toBe(0)
  })

  it('sorts by the column that was clicked and shows the direction', async () => {
    const user = userEvent.setup()
    renderPage('/tasks?filter=me')
    await waitFor(() => expect(screen.getAllByTestId('task-row').length).toBeGreaterThan(0))

    await user.click(screen.getByTestId('datatable-header-created_at'))

    await waitFor(() => expect(inboxCalls().some((c) => c.includes('sort=created_at') && c.includes('dir=asc'))).toBe(true))
    // The list is the answer of the server: the header is back with the direction of the new order.
    await waitFor(() => expect(screen.getByTestId('datatable-header-created_at')).toHaveAttribute('aria-sort', 'ascending'))
    await waitFor(() => expect(screen.getByTestId('location-search')).toHaveTextContent('sort=created_at'))

    await user.click(screen.getByTestId('datatable-header-created_at'))

    await waitFor(() => expect(inboxCalls().some((c) => c.includes('sort=created_at') && c.includes('dir=desc'))).toBe(true))
    await waitFor(() => expect(screen.getByTestId('datatable-header-created_at')).toHaveAttribute('aria-sort', 'descending'))
  })

  it('sorts by every column the server can order by', async () => {
    const user = userEvent.setup()
    renderPage('/tasks?filter=me')
    await waitFor(() => expect(screen.getAllByTestId('task-row').length).toBeGreaterThan(0))

    for (const column of ['status', 'issuer', 'assignee', 'process_code']) {
      await user.click(screen.getByTestId(`datatable-header-${column}`))
      await waitFor(() => expect(inboxCalls().some((c) => c.includes(`sort=${column}`))).toBe(true))
      await waitFor(() => expect(screen.getByTestId(`datatable-header-${column}`)).toHaveAttribute('aria-sort', 'ascending'))
    }
  })

  it('reads the order out of the URL', async () => {
    renderPage('/tasks?filter=me&sort=issuer&dir=desc')
    await waitFor(() => expect(inboxCalls().some((c) => c.includes('sort=issuer') && c.includes('dir=desc'))).toBe(true))
    await waitFor(() => expect(screen.getByTestId('datatable-header-issuer')).toHaveAttribute('aria-sort', 'descending'))
  })
})

describe('SR-13 (T-4481): the texts of the list are in the catalog', () => {
  it('the column headers and the status filter are the words of the catalog', async () => {
    renderPage('/tasks?filter=me')
    await waitFor(() => expect(screen.getAllByTestId('task-row').length).toBeGreaterThan(0))
    const m = TASK_MESSAGES.en
    expect(screen.getByTestId('datatable-header-created_at')).toHaveTextContent(m.colCreated)
    expect(screen.getByTestId('datatable-header-status')).toHaveTextContent(m.colStatus)
    expect(screen.getByTestId('datatable-header-issuer')).toHaveTextContent(m.colIssuer)
    expect(screen.getByTestId('datatable-header-assignee')).toHaveTextContent(m.colAssignee)
    expect(screen.getByTestId('datatable-header-process_code')).toHaveTextContent(m.definition)
    expect(statusFilter()).toHaveTextContent(m.statusAll)
  })
})

describe('SR-13 (T-4481): the empty list names the status the user picked', () => {
  it('the empty state of a status is the title of that status', async () => {
    const m = TASK_MESSAGES.en
    // Every status: the list of the search holds nothing.
    const first = renderPage('/tasks?filter=me&search=nothing-matches-this')
    await waitFor(() => expect(screen.getByTestId('task-inbox-empty')).toHaveTextContent(m.emptyTitle))
    first.unmount()

    // The pending tasks of the group view are there, so the list of the group view under CANCELLED is empty.
    const second = renderPage('/tasks?filter=group&status=CANCELLED')
    await waitFor(() => expect(screen.getByTestId('task-inbox-empty')).toHaveTextContent(m.emptyTitleCancelled))
    second.unmount()

    const third = renderPage('/tasks?filter=group&status=COMPLETED')
    await waitFor(() => expect(screen.getByTestId('task-inbox-empty')).toHaveTextContent(m.emptyTitleCompleted))
    third.unmount()

    const fourth = renderPage('/tasks?filter=me&status=PENDING&search=nothing-matches-this')
    await waitFor(() => expect(screen.getByTestId('task-inbox-empty')).toHaveTextContent(m.emptyTitlePending))
    fourth.unmount()
  })
})
