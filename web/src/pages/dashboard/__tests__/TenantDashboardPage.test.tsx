// @vitest-environment jsdom
/** T-5430 (and T-1435): the home page shows my tasks first, the process cards only for who may open the process
 *  pages, and the install guide last. T-5435: the tile of the running processes shows their number — the number
 *  of the page the list answers, a longer list as a lower bound ("25+"), never a total the server did not give. */
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, screen, within } from '@testing-library/react'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { MemoryRouter } from 'react-router-dom'
import { readFileSync } from 'node:fs'
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import { renderWithAccess } from '@/auth/access/testing'
import type { AccessState } from '@/auth/access/types'
import { GLOSSARY } from '@/i18n/glossary'
import { useUiLocaleStore } from '@/i18n/uiLocaleStore'
import TenantDashboardPage from '../TenantDashboardPage'
import { dashboardMessages } from '../dashboardMessages'
expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({
    session: { token: 'tok', display_name: 'U', loginSource: null, tenant_slug: 't', tenant_display_name: 'T Co', tenant_id: 'tid-1', tenant_type: 'production' },
  }),
}))
const m = vi.hoisted(() => ({ defs: vi.fn(), inst: vi.fn(), get: vi.fn(), inbox: vi.fn() }))
vi.mock('@/api/definitions', () => ({ definitionsApi: { list: m.defs } }))
vi.mock('@/api/instances', () => ({ instancesApi: { list: m.inst, get: m.get } }))
vi.mock('@/api/me', () => ({ meApi: { listInstalledModules: vi.fn().mockResolvedValue({ installed_modules: [] }) } }))
vi.mock('@/api/tasks', () => ({ tasksApi: { inbox: m.inbox } }))

const access = (permissions: string[]): AccessState => ({ status: 'ready', info: { roles: [], platform_tenant: false, permissions } })
const WORKER = access(['TasksRead'])
const MANAGER = access(['TasksRead', 'DefinitionsRead', 'InstancesRead'])
const NOBODY = access(['MyAccessRead'])

function task(n: number, extra: Record<string, unknown> = {}) {
  return {
    id: `task-${n}`,
    instance_id: `inst-${n}`,
    token_id: 'tok',
    node_id: `step_${n}`,
    node_name: `Check the order ${n}`,
    status: 'PENDING',
    created_at: '2026-01-01T09:00:00Z',
    process_code: `Purchase ${n}`,
    ...extra,
  }
}

function renderDash(state: AccessState) {
  const qc = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  return renderWithAccess(
    <QueryClientProvider client={qc}>
      <MemoryRouter>
        <TenantDashboardPage />
      </MemoryRouter>
    </QueryClientProvider>,
    state,
  )
}

/** A positive condition: `a` comes before `b` in the document. */
const before = (a: Element, b: Element) => !!(a.compareDocumentPosition(b) & Node.DOCUMENT_POSITION_FOLLOWING)

beforeEach(() => {
  m.defs.mockResolvedValue({ items: [] })
  m.inst.mockResolvedValue({ items: [] })
  m.get.mockResolvedValue({ variables: {} })
  m.inbox.mockResolvedValue({ items: [] })
})
afterEach(() => {
  cleanup()
  vi.unstubAllGlobals()
  useUiLocaleStore.getState().setLocaleTransient(null)
  vi.clearAllMocks()
})

describe('T-5430 my tasks', () => {
  it('M1 the first five of my open tasks, each opening its task, then all my tasks', async () => {
    m.inbox.mockResolvedValue({ items: [1, 2, 3, 4, 5, 6, 7].map((n) => task(n)) })
    renderDash(WORKER)
    const rows = await screen.findAllByTestId('my-tasks-row')
    expect(rows).toHaveLength(5)
    expect(m.inbox).toHaveBeenCalledWith({ filter: 'me', status: 'PENDING' })
    expect(within(rows[0]!).getByRole('link')).toHaveAttribute('href', '/tasks?task=task-1')
    expect(rows[0]).toHaveTextContent('Check the order 1')
    expect(await within(rows[0]!).findByText('Purchase 1')).toBeInTheDocument()
    expect(screen.getByTestId('my-tasks-all')).toHaveAttribute('href', '/tasks')
  })

  it.each(['en', 'ru', 'kk'] as const)('M3 %s: no task is one line, not a large empty block', async (loc) => {
    useUiLocaleStore.getState().setLocaleTransient(loc)
    renderDash(WORKER)
    expect(await screen.findByTestId('my-tasks-empty')).toHaveTextContent(dashboardMessages[loc].noTasks)
    expect(screen.queryByTestId('empty-state')).toBeNull()
  })

  it('M4 without TasksRead there is no block and no request', async () => {
    renderDash(NOBODY)
    expect(await screen.findByTestId('tenant-dashboard-heading')).toHaveTextContent('T Co')
    expect(screen.queryByTestId('my-tasks')).toBeNull()
    expect(m.inbox).not.toHaveBeenCalled()
  })

  it('M5 a failed read shows an error with a retry', async () => {
    m.inbox.mockRejectedValue(new Error('boom'))
    renderDash(WORKER)
    expect(await screen.findByRole('button', { name: /retry|try again/i })).toBeInTheDocument()
    expect(screen.queryByTestId('my-tasks-empty')).toBeNull()
  })
})

describe('T-5430 process cards and order', () => {
  it('P1 who does not manage processes: no process card, no counter, no definitions or instances request', async () => {
    renderDash(WORKER)
    await screen.findByTestId('my-tasks-empty')
    expect(screen.queryByTestId('tile-definitions')).toBeNull()
    expect(screen.queryByTestId('tile-instances')).toBeNull()
    expect(screen.queryByTestId('tile-tasks')).toBeNull()
    expect(screen.queryByTestId('tile-instances-count')).toBeNull()
    expect(screen.queryByText(/do not have access/i)).toBeNull()
    expect(m.defs).not.toHaveBeenCalled()
    expect(m.inst).not.toHaveBeenCalled()
  })

  it('P2 who may open the process pages: the cards, after my tasks, and the number of the running processes', async () => {
    m.defs.mockResolvedValue({ items: [{ id: 'd1', name: 'Onboarding' }] })
    m.inst.mockResolvedValue({ items: [1, 2, 3].map((n) => ({ instance_id: `i-${n}`, status: 'ACTIVE' })), next_cursor: null })
    renderDash(MANAGER)
    expect(await screen.findByRole('link', { name: 'Onboarding' })).toHaveAttribute('href', '/definitions/d1')
    expect(screen.getByTestId('tile-instances-link')).toHaveAttribute('href', '/instances')
    expect(await screen.findByTestId('tile-instances-count')).toHaveTextContent('3')
    expect(m.inst).toHaveBeenCalledWith({ status: ['ACTIVE'], page_size: 25 })
    expect(before(screen.getByTestId('my-tasks'), screen.getByTestId('tenant-dashboard-grid'))).toBe(true)
  })

  it('P2b a longer list of running processes: the number is a lower bound, never a total the server did not give', async () => {
    m.inst.mockResolvedValue({ items: [1, 2].map((n) => ({ instance_id: `i-${n}`, status: 'ACTIVE' })), next_cursor: 'more' })
    renderDash(MANAGER)
    const badge = await screen.findByTestId('tile-instances-count')
    expect(badge).toHaveTextContent('2+')
    expect(badge).toHaveAttribute('aria-label', 'At least 2 running processes')
  })

  it('P2c while the number is on its way: a placeholder, never a zero', async () => {
    m.inst.mockImplementation(() => new Promise(() => {}))
    renderDash(MANAGER)
    await screen.findByTestId('tile-instances')
    expect(screen.queryByTestId('tile-instances-count')).toBeNull()
    expect(screen.getAllByTestId('skeleton').length).toBeGreaterThan(0)
  })

  it.each(['en', 'ru', 'kk'] as const)('P2d %s: the tile of the running processes takes the word of the glossary', async (loc) => {
    useUiLocaleStore.getState().setLocaleTransient(loc)
    m.inst.mockResolvedValue({ items: [], next_cursor: null })
    renderDash(MANAGER)
    const tile = await screen.findByTestId('tile-instances')
    expect(within(tile).getByRole('heading')).toHaveTextContent(GLOSSARY['nav.runningProcesses'][loc])
  })

  it('P3 the install guide is the last block, a closed line, on a phone', async () => {
    vi.stubGlobal('matchMedia', (query: string) => ({
      matches: query.includes('max-width'),
      addEventListener: () => undefined,
      removeEventListener: () => undefined,
    }))
    renderDash(MANAGER)
    const guide = await screen.findByTestId('install-hint-entry')
    expect(screen.queryByTestId('install-hint')).toBeNull()
    expect(before(await screen.findByTestId('tenant-dashboard-grid'), guide)).toBe(true)
    expect(screen.getByTestId('tenant-dashboard').lastElementChild).toBe(guide)
  })

  it.each([
    ['en', 'Change of asset kind', 'Asset write-off'],
    ['ru', 'Смена вида актива', 'Списание актива'],
    ['kk', 'Актив түрін ауыстыру', 'Активті есептен шығару'],
  ] as const)('T2/T3 %s: friendly definition names, raw key only in title', async (loc, a, b) => {
    useUiLocaleStore.getState().setLocaleTransient(loc)
    m.defs.mockResolvedValue({ items: [{ id: 'd1', name: 'assets_kind_change' }, { id: 'd2', name: 'assets_writeoff' }] })
    const { container } = renderDash(MANAGER)
    expect(await screen.findByText(a)).toHaveAttribute('title', 'assets_kind_change')
    expect(screen.getByText(b)).toBeInTheDocument()
    expect(screen.queryByText('assets_kind_change')).toBeNull()
    expect(container.textContent).not.toMatch(/BPM|workspace/i)
  })
})

describe('T-2201 dashboard at 390 px', () => {
  it('N1 no fixed 3-column grid or fixed padding inline; CSS stacks tiles and shrinks padding', async () => {
    renderDash(MANAGER)
    const grid = await screen.findByTestId('tenant-dashboard-grid')
    expect(grid.getAttribute('style') ?? '').not.toMatch(/repeat\(3/)
    expect(screen.getByTestId('tenant-dashboard').getAttribute('style') ?? '').not.toMatch(/padding/)
    const css = readFileSync('src/styles/base.css', 'utf8')
    expect(css).toMatch(/\.lf-dashboard__grid\s*\{[^}]*minmax\(min\(100%/)
    expect(css).toMatch(/@media \(max-width: 600px\)\s*\{\s*\.lf-dashboard\s*\{\s*padding/)
  })
})
