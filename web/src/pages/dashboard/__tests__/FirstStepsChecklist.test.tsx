// @vitest-environment jsdom
/** REQ-958: the first-steps checklist of the home screen: nine steps in order, one read per type, three states,
 *  the next step, links by permission, the collapsed line, the hidden flag and the three languages. */
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, screen, waitFor } from '@testing-library/react'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { MemoryRouter } from 'react-router-dom'
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import { renderWithAccess } from '@/auth/access/testing'
import type { AccessState } from '@/auth/access/types'
import { useUiLocaleStore } from '@/i18n/uiLocaleStore'
import { FirstStepsChecklist, FIRST_STEPS } from '../FirstStepsChecklist'
import { firstStepsMessages } from '../firstStepsMessages'
import TenantDashboardPage from '../TenantDashboardPage'
import { useInstalledModules } from '@/hooks/useInstalledModules'
expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({ isAuthenticated: true, session: { tenant_id: 'tid-1', tenant_slug: 't', display_name: 'U' } }),
}))
const m = vi.hoisted(() => ({ modules: vi.fn(), query: vi.fn(), defs: vi.fn(), inst: vi.fn(), tasks: vi.fn() }))
vi.mock('@/api/definitions', () => ({ definitionsApi: { list: m.defs } }))
vi.mock('@/api/instances', () => ({ instancesApi: { list: m.inst } }))
vi.mock('@/api/tasks', () => ({ tasksApi: { list: m.tasks } }))
vi.mock('@/api/me', () => ({ meApi: { listInstalledModules: m.modules } }))
vi.mock('@/api/entities', () => ({ entitiesApi: { queryRecords: m.query } }))

const ALL_MODULES = ['org', 'locations', 'catalog_items', 'stock']
const mods = (ids: string[]) => ({ installed_modules: ids.map((module_id) => ({ module_id, version: '1' })) })
const access = (permissions: string[]): AccessState => ({ status: 'ready', info: { roles: [], platform_tenant: false, permissions } })
const ADMIN = access(['OrgStructureWrite', 'OrgEmployeesWrite', 'LocationsWrite', 'EntitiesRecordsImport', 'CatalogLotsWrite', 'StockRead', 'StockPost', 'ModulesManage'])
const STOCK_ONLY = access(['StockRead', 'StockPost'])
const READ_ONLY = access(['TasksRead'])

/** A positive sentinel in the same QueryClient: it draws once the installed-modules data is applied, so an
 *  absence asserted after it is an absence with the modules known. */
function ModulesReady(): JSX.Element | null {
  const { data } = useInstalledModules()
  return data ? <span data-testid="modules-ready">{data.length}</span> : null
}

function renderList(state: AccessState, ui = <FirstStepsChecklist />) {
  const qc = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  return renderWithAccess(
    <QueryClientProvider client={qc}>
      <MemoryRouter>{ui}</MemoryRouter>
    </QueryClientProvider>,
    state,
  )
}

/** Types that hold a record; every other type answers an empty page. */
function holds(types: string[]) {
  m.query.mockImplementation(async (type: string) => ({ items: types.includes(type) ? [{ id: 'r' }] : [] }))
}

beforeEach(() => {
  window.sessionStorage.clear()
  m.modules.mockResolvedValue(mods(ALL_MODULES))
  holds([])
})
afterEach(() => {
  cleanup()
  useUiLocaleStore.getState().setLocaleTransient(null)
  vi.clearAllMocks()
})

const TYPES = FIRST_STEPS.map((s) => s.type)

describe('first steps checklist', () => {
  it('F1 nine steps in the order of the table, nothing else', async () => {
    renderList(ADMIN)
    await screen.findByTestId('first-steps-checklist')
    const ids = screen.getAllByTestId(/^first-steps-step-/).map((e) => e.getAttribute('data-testid'))
    expect(ids).toEqual(TYPES.map((t) => `first-steps-step-${t}`))
    expect(TYPES).toEqual(['org_legal_entity', 'org_site', 'org_unit', 'org_position', 'org_employee', 'location_node', 'location_org_unit_link', 'catalog_uom', 'catalog_item'])
    expect(screen.getByTestId('first-steps-optional-org_position')).toBeInTheDocument()
  })

  it('F2 one query per type: active, not deleted, page_size 1, and no count drawn', async () => {
    holds(['org_legal_entity'])
    renderList(ADMIN)
    await waitFor(() => expect(m.query).toHaveBeenCalledTimes(9))
    for (const type of TYPES) {
      expect(m.query).toHaveBeenCalledWith(type, {
        filters: [{ field: 'active', op: 'eq', value: true }, { field: 'deleted', op: 'eq', value: false }],
        page_size: 1,
      })
    }
    await screen.findByTestId('first-steps-checklist')
    expect(screen.getByTestId('first-steps-checklist').textContent).not.toMatch(/\d/)
  })

  it('F3 steps of a module that is not installed are not drawn; none installed: no list', async () => {
    m.modules.mockResolvedValue(mods(['org']))
    renderList(ADMIN)
    await screen.findByTestId('first-steps-checklist')
    expect(screen.getAllByTestId(/^first-steps-step-/)).toHaveLength(5)
    expect(screen.queryByTestId('first-steps-goal')).toBeNull()
    expect(m.query).not.toHaveBeenCalledWith('location_node', expect.anything())
    cleanup()
    m.modules.mockResolvedValue(mods(['assets']))
    m.query.mockClear()
    renderList(ADMIN, <><ModulesReady /><FirstStepsChecklist /></>)
    await screen.findByTestId('modules-ready')
    expect(screen.queryByTestId('first-steps-checklist')).toBeNull()
    expect(screen.queryByTestId('first-steps-collapsed')).toBeNull()
    expect(m.query).not.toHaveBeenCalled()
  })

  it('F3b without stock: org, locations, catalog_items show their steps and no goal line', async () => {
    m.modules.mockResolvedValue(mods(['org', 'locations', 'catalog_items']))
    renderList(ADMIN)
    await screen.findByTestId('first-steps-checklist')
    expect(screen.getAllByTestId(/^first-steps-step-/)).toHaveLength(9)
    expect(screen.queryByTestId('first-steps-goal')).toBeNull()
    expect(screen.queryByTestId('first-steps-goal-link')).toBeNull()
  })

  it('F4 loading and a failed read are unknown: no link, never the next step', async () => {
    m.query.mockImplementation(async (type: string) => {
      if (type === 'org_legal_entity') throw new Error('boom')
      return new Promise(() => {})
    })
    renderList(ADMIN)
    const first = await screen.findByTestId('first-steps-step-org_legal_entity')
    await waitFor(() => expect(first).toHaveAttribute('data-state', 'unknown'))
    const t = firstStepsMessages.en
    expect(first.textContent).toContain(t.unknown)
    expect(screen.queryByTestId('first-steps-link-org_legal_entity')).toBeNull()
    expect(screen.getByTestId('first-steps-step-org_site')).toHaveAttribute('data-state', 'unknown')
    expect(document.querySelectorAll('[data-next="true"]')).toHaveLength(0)
  })

  it('F4b a failed first required read, then a not-done step: nothing is the next step', async () => {
    m.query.mockImplementation(async (type: string) => {
      if (type === 'org_legal_entity') throw new Error('boom')
      return { items: [] }
    })
    renderList(ADMIN)
    await waitFor(() => expect(screen.getByTestId('first-steps-step-org_site')).toHaveAttribute('data-state', 'notDone'))
    expect(screen.getByTestId('first-steps-step-org_legal_entity')).toHaveAttribute('data-state', 'unknown')
    expect(document.querySelectorAll('[data-next="true"]')).toHaveLength(0)
  })

  it('F5 the next step is the first not done and not optional; the earlier ones are done', async () => {
    holds(['org_legal_entity', 'org_site'])
    renderList(ADMIN)
    await waitFor(() => expect(screen.getByTestId('first-steps-step-org_unit')).toHaveAttribute('data-next', 'true'))
    expect(document.querySelectorAll('[data-next="true"]')).toHaveLength(1)
    expect(screen.getByTestId('first-steps-step-org_legal_entity')).toHaveAttribute('data-state', 'done')
    expect(screen.getByTestId('first-steps-step-org_site')).toHaveAttribute('data-state', 'done')
    expect(screen.getByTestId('first-steps-step-org_unit').textContent).toContain(firstStepsMessages.en.next)
  })

  it('F6 the position is never the next step and does not hold the list open', async () => {
    holds(['org_legal_entity', 'org_site', 'org_unit', 'org_employee', 'location_node', 'location_org_unit_link', 'catalog_uom', 'catalog_item'])
    renderList(ADMIN)
    expect(await screen.findByTestId('first-steps-collapsed')).toBeInTheDocument()
    fireEvent.click(screen.getByTestId('first-steps-open'))
    expect(await screen.findByTestId('first-steps-checklist')).toBeInTheDocument()
    expect(document.querySelectorAll('[data-next="true"]')).toHaveLength(0)
    expect(screen.getByTestId('first-steps-step-org_position')).toHaveAttribute('data-state', 'notDone')
  })

  it('F7a a holder of every atom: every step has its link and the goal line links', async () => {
    renderList(ADMIN)
    await screen.findByTestId('first-steps-checklist')
    const routes: Record<string, string> = {
      org_legal_entity: '/admin/org/legal-entities', org_site: '/admin/org/sites', org_unit: '/admin/org/units',
      org_position: '/admin/org/positions', org_employee: '/admin/org/employees', location_node: '/admin/locations',
      location_org_unit_link: '/admin/locations/links', catalog_uom: '/admin/import', catalog_item: '/admin/import',
    }
    await waitFor(() => expect(screen.getByTestId('first-steps-step-catalog_item')).toHaveAttribute('data-state', 'notDone'))
    for (const [type, href] of Object.entries(routes)) {
      expect(screen.getByTestId(`first-steps-link-${type}`)).toHaveAttribute('href', href)
    }
    expect(screen.getByTestId('first-steps-goal-link')).toHaveAttribute('href', '/admin/stock/documents/new')
  })

  it('F7b a holder of the stock atoms only: steps without a link, name the administrator, goal links', async () => {
    renderList(STOCK_ONLY)
    await screen.findByTestId('first-steps-checklist')
    for (const type of TYPES) {
      expect(screen.queryByTestId(`first-steps-link-${type}`)).toBeNull()
      expect(screen.getByTestId(`first-steps-step-${type}`).textContent).toContain(firstStepsMessages.en.adminOnly)
    }
    expect(screen.getByTestId('first-steps-goal-link')).toHaveAttribute('href', '/admin/stock/documents/new')
  })

  it('F7d a holder of the stock atoms only: a done step has no link and still names the administrator', async () => {
    holds(['org_legal_entity', 'org_site'])
    renderList(STOCK_ONLY)
    await screen.findByTestId('first-steps-checklist')
    await waitFor(() => expect(screen.getByTestId('first-steps-step-org_legal_entity')).toHaveAttribute('data-state', 'done'))
    for (const type of ['org_legal_entity', 'org_site']) {
      expect(screen.getByTestId(`first-steps-step-${type}`)).toHaveAttribute('data-state', 'done')
      expect(screen.queryByTestId(`first-steps-link-${type}`)).toBeNull()
      expect(screen.getByTestId(`first-steps-step-${type}`).textContent).toContain(firstStepsMessages.en.adminOnly)
    }
  })

  it('F7c a caller that only reads sees no list', async () => {
    renderList(READ_ONLY, <><ModulesReady /><FirstStepsChecklist /></>)
    await screen.findByTestId('modules-ready')
    expect(screen.queryByTestId('first-steps-checklist')).toBeNull()
    expect(screen.queryByTestId('first-steps-collapsed')).toBeNull()
    expect(m.query).not.toHaveBeenCalled()
  })

  it('F8 every required step done: one line with the goal link; a required step open: the full list', async () => {
    holds(TYPES)
    renderList(ADMIN)
    expect(await screen.findByTestId('first-steps-collapsed')).toBeInTheDocument()
    expect(screen.getByTestId('first-steps-goal-link')).toHaveAttribute('href', '/admin/stock/documents/new')
    expect(screen.queryByTestId('first-steps-checklist')).toBeNull()
    cleanup()
    holds(TYPES.filter((t) => t !== 'catalog_item'))
    renderList(ADMIN)
    expect(await screen.findByTestId('first-steps-checklist')).toBeInTheDocument()
    expect(screen.queryByTestId('first-steps-collapsed')).toBeNull()
  })

  it('F8a collapsed line: the goal link needs StockRead too', async () => {
    holds(TYPES)
    renderList(access(['OrgStructureWrite', 'OrgEmployeesWrite', 'LocationsWrite', 'EntitiesRecordsImport', 'CatalogLotsWrite']))
    expect(await screen.findByTestId('first-steps-collapsed')).toBeInTheDocument()
    expect(screen.queryByTestId('first-steps-goal-link')).toBeNull()
  })

  it('F8b collapsed without stock has no goal link', async () => {
    m.modules.mockResolvedValue(mods(['org']))
    holds(['org_legal_entity', 'org_site', 'org_unit', 'org_employee'])
    renderList(ADMIN)
    expect(await screen.findByTestId('first-steps-collapsed')).toBeInTheDocument()
    expect(screen.queryByTestId('first-steps-goal-link')).toBeNull()
  })

  it('F9 hide writes the session storage flag, show opens the list again', async () => {
    renderList(ADMIN)
    fireEvent.click(await screen.findByTestId('first-steps-hide'))
    expect(screen.queryByTestId('first-steps-checklist')).toBeNull()
    const keys = Object.keys(window.sessionStorage).filter((k) => k.startsWith('letflow.firstStepsHidden.'))
    expect(keys).toHaveLength(1)
    expect(keys[0]).toContain('U')
    expect(window.localStorage.getItem(keys[0]!)).toBeNull()
    cleanup()
    renderList(ADMIN)
    expect(await screen.findByTestId('first-steps-hidden')).toBeInTheDocument()
    fireEvent.click(screen.getByTestId('first-steps-show'))
    expect(await screen.findByTestId('first-steps-checklist')).toBeInTheDocument()
    expect(Object.keys(window.sessionStorage).filter((k) => k.startsWith('letflow.firstStepsHidden.'))).toHaveLength(0)
  })

  it('F9b a browser that refuses the storage keeps the choice for this page load', async () => {
    const spy = vi.spyOn(Storage.prototype, 'setItem').mockImplementation(() => { throw new Error('denied') })
    renderList(ADMIN)
    fireEvent.click(await screen.findByTestId('first-steps-hide'))
    expect(screen.queryByTestId('first-steps-checklist')).toBeNull()
    spy.mockRestore()
  })

  it('F10 the words exist in three languages', async () => {
    for (const loc of ['ru', 'kk'] as const) {
      useUiLocaleStore.getState().setLocaleTransient(loc)
      renderList(ADMIN)
      expect((await screen.findByTestId('first-steps-checklist')).querySelector('h2')?.textContent).toBe(firstStepsMessages[loc].title)
      cleanup()
    }
    expect(firstStepsMessages.ru.title).toBe('Первые шаги')
    expect(firstStepsMessages.kk.stepItem).toBe('Номенклатура')
  })

  it('F11 on the real home screen the list follows the banner and precedes the tiles', async () => {
    m.modules.mockResolvedValue(mods(ALL_MODULES))
    m.defs.mockResolvedValue({ items: [] })
    m.inst.mockResolvedValue({ items: [] })
    m.tasks.mockResolvedValue({ items: [] })
    renderList(ADMIN, <TenantDashboardPage />)
    const banner = await screen.findByTestId('modules-first-login-hint')
    const list = await screen.findByTestId('first-steps-checklist')
    const grid = await screen.findByTestId('tenant-dashboard-grid')
    expect(banner.compareDocumentPosition(list) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy()
    expect(list.compareDocumentPosition(grid) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy()
    const unknown = screen.queryByTestId('tenant-unknown-banner')
    if (unknown) expect(unknown.compareDocumentPosition(list) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy()
  })
})
