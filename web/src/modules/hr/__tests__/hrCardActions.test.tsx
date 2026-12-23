// @vitest-environment jsdom
/** REQ-939 part 2 (SR-17, BP-HR-03): the actions of the employee card and the row of links to the
 *  hirings screen and the two hiring registers (criteria 4 to 8).
 *
 *  Invented people only (D-261). */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, render, screen } from '@testing-library/react'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { MemoryRouter, useRoutes } from 'react-router-dom'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import { ACCESS_FIXTURES, type AccessFixtureName } from '@/auth/access/fixtures'
import { useUiLocaleStore } from '@/i18n/uiLocaleStore'
import { hrMessages } from '../hrMessages'
import { hrRouteObjects } from '../hrRoutes'

expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid-hr' }, isAuthenticated: true }),
}))
const clientMock = vi.hoisted(() => ({ get: vi.fn(), post: vi.fn(), patch: vi.fn(), put: vi.fn() }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))
const entitiesMock = vi.hoisted(() => ({ queryRecords: vi.fn() }))
vi.mock('@/api/entities', () => ({ entitiesApi: { queryRecords: entitiesMock.queryRecords } }))

const EMPLOYEES_PATH = '/api/v1/modules/hr/employees'
const CARD_PATH = `${EMPLOYEES_PATH}/card-1`

/** An invented working employee with a probation that is not marked yet. */
const CARD = {
  record_id: 'card-1',
  personnel_number: '000001',
  org_unit_id: 'unit-1',
  position_id: 'pos-1',
  surname: 'Invented',
  name: 'Employee',
  patronymic: 'Testovich',
  gender: 'male',
  status: 'working',
  probation_end_date: '2026-12-31',
}

const LINKS: [string, string][] = [
  ['hr-employee-link-hirings', '/admin/hr/hirings'],
  ['hr-employee-link-registers-contracts', '/admin/hr/registers/contracts'],
  ['hr-employee-link-registers-assignments', '/admin/hr/registers/assignments'],
]

const LABEL_KEYS = [
  'hr.employees.card.links.label',
  'hr.employees.card.links.hirings',
  'hr.employees.card.links.contracts',
  'hr.employees.card.links.assignments',
]

function fakeServer(card: Record<string, unknown> | (() => Promise<unknown>) = CARD) {
  clientMock.get.mockImplementation(async (path: string) => {
    const p = String(path)
    if (p === CARD_PATH) return typeof card === 'function' ? card() : card
    if (p.startsWith(EMPLOYEES_PATH)) return { items: [], next_cursor: null }
    return {}
  })
  entitiesMock.queryRecords.mockImplementation(async () => ({ items: [], next_cursor: null }))
}

function Routes() {
  return useRoutes(hrRouteObjects)
}

/** `permissions`, and optionally the fixture (picked by key, never by role name) whose roles the caller has. */
function renderCard(permissions: readonly string[] = ['HrAccess'], fixture?: AccessFixtureName) {
  const info = {
    roles: fixture ? ACCESS_FIXTURES[fixture].roles : [],
    platform_tenant: false,
    permissions: [...permissions],
  }
  const qc = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  return render(
    <QueryClientProvider client={qc}>
      <AccessStateProvider state={{ status: 'ready', info }}>
        <MemoryRouter initialEntries={['/admin/hr/employees/card-1']}>
          <Routes />
        </MemoryRouter>
      </AccessStateProvider>
    </QueryClientProvider>,
  )
}

/** The card is on the screen (its name is the title of the pane). */
async function cardLoaded() {
  await screen.findByTestId('hr-employee-card-status')
}

function expectLinks() {
  for (const [testId, path] of LINKS) {
    expect(screen.getByTestId(testId)).toHaveAttribute('href', path)
  }
}

function expectNoLinks() {
  expect(screen.queryByTestId('hr-employee-card-links')).not.toBeInTheDocument()
  for (const [testId] of LINKS) expect(screen.queryByTestId(testId)).not.toBeInTheDocument()
}

const WRITE_CONTROLS = [
  'hr-employee-card-edit',
  'hr-employee-card-archive',
  'hr-employee-card-dismiss',
  'hr-employee-probation-mark',
]

beforeEach(() => {
  clientMock.get.mockReset()
  entitiesMock.queryRecords.mockReset()
  useUiLocaleStore.getState().setLocaleTransient(null)
})
afterEach(() => cleanup())

describe('REQ-939 the actions of the employee card', () => {
  it('AC4 every control of the table is on the card with its test id: edit, archive, dismiss, print, probation mark, and the three links', async () => {
    fakeServer()
    renderCard()
    await cardLoaded()
    for (const testId of [...WRITE_CONTROLS, 'hr-employee-card-print']) {
      expect(screen.getByTestId(testId)).toBeInTheDocument()
    }
    expectLinks()
  })

  it('AC5 the row of links is between the header and the tabs; each link points at its path (the registers by their own address)', async () => {
    fakeServer()
    renderCard()
    await cardLoaded()
    const row = screen.getByTestId('hr-employee-card-links')
    const follows = (a: Element, b: Element) =>
      (a.compareDocumentPosition(b) & Node.DOCUMENT_POSITION_FOLLOWING) !== 0
    expect(follows(screen.getByTestId('hr-employee-card-status'), row)).toBe(true)
    expect(follows(row, screen.getByRole('tablist'))).toBe(true)
    expect(row).toHaveAccessibleName('Related screens')
    // The row holds the three links and nothing else: no number, no count, no tile.
    expect(row.querySelectorAll('a')).toHaveLength(3)
    expect(row.textContent).not.toMatch(/\d/)
    expectLinks()
  })

  it('AC6 role walk: a caller with HrAccess sees the card and the three links; a storekeeper or an auditor without the grant gets permission-denied and no link; the director with HrOrdersSignRead alone gets permission-denied on the card', async () => {
    const granted: AccessFixtureName[] = ['tenantAdmin', 'storekeeper']
    for (const fixture of granted) {
      fakeServer()
      renderCard([...ACCESS_FIXTURES[fixture].permissions, 'HrAccess'], fixture)
      await cardLoaded()
      expectLinks()
      cleanup()
    }
    const refused: [AccessFixtureName, string[]][] = [
      ['storekeeper', []],
      ['auditor', []],
      ['taskWorker', ['HrOrdersSignRead']],
    ]
    for (const [fixture, extra] of refused) {
      clientMock.get.mockReset()
      fakeServer()
      const permissions = [...ACCESS_FIXTURES[fixture].permissions, ...extra]
      expect(permissions).not.toContain('HrAccess')
      renderCard(permissions, fixture)
      expect(await screen.findByTestId('permission-denied')).toBeInTheDocument()
      expectNoLinks()
      expect(screen.queryByTestId('hr-employee-card-status')).not.toBeInTheDocument()
      expect(clientMock.get).not.toHaveBeenCalledWith(CARD_PATH)
      cleanup()
    }
  })

  it('AC7 dismissed card: no write control, the three links stay; archived card: only Restore, the links stay; loading: no link', async () => {
    fakeServer({ ...CARD, status: 'dismissed' })
    renderCard()
    await cardLoaded()
    for (const testId of WRITE_CONTROLS) expect(screen.queryByTestId(testId)).not.toBeInTheDocument()
    expect(screen.queryByTestId('hr-employee-card-restore')).not.toBeInTheDocument()
    expectLinks()
    cleanup()

    fakeServer({ ...CARD, archived: true, archived_at: '2026-12-01', archive_reason: 'Made by mistake' })
    renderCard()
    await cardLoaded()
    expect(screen.getByTestId('hr-employee-card-restore')).toBeInTheDocument()
    for (const testId of ['hr-employee-card-edit', 'hr-employee-card-archive', 'hr-employee-card-dismiss']) {
      expect(screen.queryByTestId(testId)).not.toBeInTheDocument()
    }
    expectLinks()
    cleanup()

    fakeServer(() => new Promise(() => {}))
    renderCard()
    expect(await screen.findByText('Employee card', { selector: 'h2' })).toBeInTheDocument()
    expectNoLinks()
  })

  it('AC7 the notice that the card does not exist and the load error carry no link', async () => {
    fakeServer(async () => {
      throw { status: 404, details: {} }
    })
    renderCard()
    expect(await screen.findByText('That employee card does not exist.')).toBeInTheDocument()
    expectNoLinks()
    cleanup()

    fakeServer(async () => {
      throw { status: 500, details: {} }
    })
    renderCard()
    expect(await screen.findByRole('button', { name: 'Try again' })).toBeInTheDocument()
    expectNoLinks()
  })

  it('AC8 each new label exists in en, ru and kk and the kk is not the ru', () => {
    for (const key of LABEL_KEYS) {
      for (const lang of ['en', 'ru', 'kk'] as const) expect(hrMessages[lang][key], `${lang} ${key}`).toBeTruthy()
      expect(hrMessages.kk[key], key).not.toBe(hrMessages.ru[key])
    }
  })
})
