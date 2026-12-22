// @vitest-environment jsdom
/**
 * REQ-766 criterion 4 -- a completion refused because a stock count freezes the locations shows the
 * frozen message with the number of the count that holds them (details.held_by).
 *
 * End to end: @/api/tasks and the api client are REAL; only window.fetch is stubbed (the URL router
 * returns the backend's literal 409 refusal body, the shape of
 * Response.entity_write_refused_detailed: the problem keys plus the merged extensions
 * `error`, `line_index`, `details` and `reason`). The same style as TaskInboxPage.sodMessage.test.tsx.
 */
import { describe, it, expect, vi, afterEach, beforeEach } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { screen, cleanup, waitFor } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import { MemoryRouter } from 'react-router-dom'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { TASK_MESSAGES } from '@/pages/tasks/taskMessages'
import { useUiLocaleStore } from '@/i18n/uiLocaleStore'

expect.extend(jestDomMatchers)

const events = vi.fn()

vi.mock('@/api/instances', () => ({
  instancesApi: {
    events: (...args: unknown[]) => events(...args),
    list: vi.fn(),
    get: vi.fn(),
    start: vi.fn(),
    cancel: vi.fn(),
  },
}))

vi.mock('@/auth/AuthContext', async (importOriginal) => {
  const actual = await importOriginal<typeof import('@/auth/AuthContext')>()
  return {
    ...actual,
    useAuth: () => ({
      session: {
        token: 'header.' + btoa(JSON.stringify({ sub: 'marco-id' })) + '.sig',
        display_name: 'Marco',
        loginSource: 'oidc' as const,
        tenant_slug: null,
        tenant_display_name: null,
        tenant_id: 'tenant-1',
        tenant_type: null,
      },
      isAuthenticated: true,
      isLoading: false,
      loginSource: 'oidc',
      login: vi.fn(),
      logout: vi.fn(),
      setSession: vi.fn(),
    }),
  }
})

import TaskInboxPage from '@/pages/tasks/TaskInboxPage'
import { renderWithAccess } from '@/auth/access/testing'
import { accessState, type AccessFixtureName } from '@/auth/access/fixtures'

const TASK_ID = 'task-frozen-1'
const COUNT_NUMBER = 'CNT-0007'

function row(assignee_ref: string, assignee_type: string) {
  return {
    id: TASK_ID,
    instance_id: 'inst-1',
    token_id: 'tok-1',
    node_id: 'node-1',
    node_name: 'Post',
    status: 'PENDING',
    assignee_ref,
    assignee_type,
    created_at: '2026-09-24T08:00:00Z',
  }
}

type Route = { ok: boolean; status: number; statusText: string; body: unknown }
type PostRoute = { suffix: string; response: Route }

const ok200 = (body: unknown): Route => ({ ok: true, status: 200, statusText: 'OK', body })
const conflict = (body: unknown): Route => ({
  ok: false,
  status: 409,
  statusText: 'Conflict',
  body,
})

/** The body the ledger writes for a posting that a frozen count holds
 *  (Response.entity_write_refused_detailed: the problem keys and the merged extensions). */
const FROZEN_BODY = {
  type: 'https://letflow.dev/problems/conflict',
  title: 'Conflict',
  status: 409,
  detail: 'request refused',
  trace_id: '',
  error: 'location_frozen',
  line_index: 0,
  details: { held_by: COUNT_NUMBER },
  reason: 'location_frozen',
}

function stubFetch(task: ReturnType<typeof row>, postRoute: PostRoute) {
  const calls: string[] = []
  vi.stubGlobal(
    'fetch',
    vi.fn(async (url: string, init?: RequestInit) => {
      const method = init?.method ?? 'GET'
      const path = String(url).split('?')[0]
      calls.push(`${method} ${path}`)
      let r: Route
      if (method === 'POST' && path.endsWith(postRoute.suffix)) {
        r = postRoute.response
      } else if (method === 'GET' && path.endsWith('/api/v1/tasks/inbox')) {
        r = ok200({ items: [task], next_cursor: null, count: 1 })
      } else if (method === 'GET' && path.endsWith(`/api/v1/tasks/${TASK_ID}`)) {
        r = ok200(task)
      } else {
        r = ok200({ items: [], next_cursor: null, count: 0 })
      }
      return {
        ok: r.ok,
        status: r.status,
        statusText: r.statusText,
        json: async () => r.body,
        text: async () => JSON.stringify(r.body),
        headers: { get: () => null },
      }
    }),
  )
  return calls
}

function renderPage(access: AccessFixtureName = 'platformAdmin') {
  const qc = new QueryClient({
    defaultOptions: { queries: { retry: false }, mutations: { retry: false } },
  })
  return renderWithAccess(
    <QueryClientProvider client={qc}>
      <MemoryRouter>
        <TaskInboxPage />
      </MemoryRouter>
    </QueryClientProvider>,
    accessState(access, 'marco-id'),
  )
}

async function openPanel(
  task: ReturnType<typeof row>,
  postRoute: PostRoute,
  access: AccessFixtureName = 'platformAdmin',
) {
  const calls = stubFetch(task, postRoute)
  events.mockResolvedValue({ items: [], next_cursor: null, count: 0 })
  renderPage(access)
  const user = userEvent.setup()
  await waitFor(() => expect(screen.getByTestId('task-row')).toBeInTheDocument())
  await user.click(screen.getByTestId('task-row'))
  await waitFor(() => expect(screen.getByTestId('task-detail-panel')).toBeInTheDocument())
  return { user, calls }
}

beforeEach(() => {
  useUiLocaleStore.getState().setLocaleTransient('en')
})

afterEach(() => {
  cleanup()
  vi.unstubAllGlobals()
  vi.clearAllMocks()
  useUiLocaleStore.getState().reloadFromEnvironment()
})

describe('the frozen refusal of a task (REQ-766 criterion 4)', () => {
  it('names the count that holds the locations', async () => {
    const { user } = await openPanel(row('marco-id', 'USER'), {
      suffix: `/api/v1/tasks/${TASK_ID}/complete`,
      response: conflict(FROZEN_BODY),
    })
    await user.click(await screen.findByTestId('task-complete-button'))
    const alert = await screen.findByTestId('task-error')
    expect(alert).toHaveAttribute('role', 'alert')
    expect(alert).toHaveTextContent(TASK_MESSAGES.en.errLocationFrozen)
    expect(alert).toHaveTextContent(COUNT_NUMBER)
    // the task stays: the worker completes it after the count ends
    expect(screen.getByTestId('task-complete-button')).toBeInTheDocument()
  })

  it('names the count in the language of the interface', async () => {
    useUiLocaleStore.getState().setLocaleTransient('ru')
    const { user } = await openPanel(row('marco-id', 'USER'), {
      suffix: `/api/v1/tasks/${TASK_ID}/complete`,
      response: conflict(FROZEN_BODY),
    })
    await user.click(await screen.findByTestId('task-complete-button'))
    const alert = await screen.findByTestId('task-error')
    expect(alert).toHaveTextContent(TASK_MESSAGES.ru.errLocationFrozen)
    expect(alert).toHaveTextContent(COUNT_NUMBER)
  })

  it('another refusal shows no frozen message', async () => {
    const { user } = await openPanel(row('marco-id', 'USER'), {
      suffix: `/api/v1/tasks/${TASK_ID}/complete`,
      response: conflict({ ...FROZEN_BODY, error: 'record_version_conflict', reason: 'record_version_conflict' }),
    })
    await user.click(await screen.findByTestId('task-complete-button'))
    const alert = await screen.findByTestId('task-error')
    expect(alert).toHaveTextContent(TASK_MESSAGES.en.errDocumentChanged)
    expect(alert.textContent).not.toContain(COUNT_NUMBER)
    expect(alert.textContent).not.toContain('frozen')
  })
})
