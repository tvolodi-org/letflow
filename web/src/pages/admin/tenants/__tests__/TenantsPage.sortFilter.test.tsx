// @vitest-environment jsdom
/**
 * Unit tests — SR-12 (T-4478): the status filter and the sortable column headers of the Tenants screen.
 *
 * The filter and the sort are the SERVER's work: the screen sends `status`, `sort` and `direction` to
 * GET /api/v1/tenants and keeps the rows in the order the server sent (the table is in the controlled sort
 * mode). The state lives in the URL query, so a reload keeps it.
 *
 * These tests read what the screen ASKED for (the filters of the read) and what it SHOWS (the header of the
 * table, the address bar). A click on a header updates the state in the next macrotask (ISS-0662, see
 * web/src/utils/deferClickState.ts), so the assertions wait for it.
 *
 * The filters of the read and the address bar are the SAME state (the URL holds it), but they are OBSERVED
 * at two different moments: the mocked read records the filters while the screen RENDERS, the address bar
 * shows them when the router's navigation COMMITS. On a loaded host the commit lands after the render, so
 * a read of the address bar taken right after the filters were seen can still read the OLD location. Every
 * assertion about the address bar therefore waits for what it asserts (it is inside the same waitFor as the
 * filters, or in a waitFor of its own).
 *
 * The same holds for the CLICK that comes next: the direction of a click is read from the sort state of the
 * header that owns the clicked handler, and that state is COMMITTED with the DOM. A click taken after the
 * render but before the commit still reaches the previous header, so a click waits for the header's own
 * committed state (its aria-sort) before it is fired.
 */

import { describe, it, expect, vi, afterEach, beforeEach } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { screen, cleanup, fireEvent, within, waitFor } from '@testing-library/react'
import { MemoryRouter, useLocation } from 'react-router-dom'
expect.extend(jestDomMatchers)

vi.mock('@tanstack/react-query', () => ({
  useQuery: vi.fn(),
  useMutation: vi.fn(() => ({
    mutate: vi.fn(),
    isPending: false,
    isError: false,
  })),
  useQueryClient: vi.fn(() => ({
    invalidateQueries: vi.fn(),
  })),
}))

vi.mock('@/auth/AuthContext', () => ({
  useAuth: vi.fn(),
}))

import { useQuery } from '@tanstack/react-query'
import { useAuth } from '@/auth/AuthContext'
import TenantsPage from '@/pages/admin/tenants/TenantsPage'
import type { Tenant, TenantListResponse } from '@/api/tenants'
import { renderWithAccess } from '@/auth/access/testing'

const mockUseQuery = vi.mocked(useQuery)
const mockUseAuth = vi.mocked(useAuth)

// ── Fixtures ──────────────────────────────────────────────────────────────────

const ADMIN_SESSION = {
  token: 'tok',
  display_name: 'Admin',
  loginSource: null as null,
  tenant_slug: 'platform',
  tenant_display_name: 'Platform',
  tenant_id: 'tid-platform',
  tenant_type: 'production' as const,
}

function tenant(slug: string, status: 'active' | 'inactive' = 'active'): Tenant {
  return {
    slug,
    display_name: `Display ${slug}`,
    idp_realm_id: `${slug}-realm`,
    status,
    inserted_at: '2026-01-01T00:00:00Z',
    tenant_type: 'production',
  }
}

/** A tenant of the test kind: its row carries the badge of the test kind. */
function testTenant(slug: string): Tenant {
  return { ...tenant(slug), tenant_type: 'test' }
}

const LIST: TenantListResponse = {
  items: [tenant('tenant-a'), tenant('tenant-b', 'inactive')],
  next_cursor: null,
  count: 2,
}

/** Every set of filters the screen asked the server for, in call order. */
let askedFilters: Record<string, unknown>[] = []

function installUseQueryMock(): void {
  askedFilters = []
  mockUseQuery.mockImplementation((opts: unknown) => {
    const { queryKey } = opts as { queryKey: readonly unknown[] }
    askedFilters.push((queryKey[2] ?? {}) as Record<string, unknown>)
    return {
      data: LIST,
      isLoading: false,
      isError: false,
      error: null,
      refetch: vi.fn(),
    } as unknown as ReturnType<typeof useQuery>
  })
}

/** The same read, but the first page offers a next page (the paging test walks to page 2). */
function installPagedUseQueryMock(): void {
  askedFilters = []
  mockUseQuery.mockImplementation((opts: unknown) => {
    const { queryKey } = opts as { queryKey: readonly unknown[] }
    askedFilters.push((queryKey[2] ?? {}) as Record<string, unknown>)
    const cursor = (queryKey[2] as { cursor?: string } | undefined)?.cursor
    return {
      data: { ...LIST, next_cursor: cursor ? null : 'cursor-2' },
      isLoading: false,
      isError: false,
      error: null,
      refetch: vi.fn(),
    } as unknown as ReturnType<typeof useQuery>
  })
}

function lastFilters(): Record<string, unknown> {
  return askedFilters[askedFilters.length - 1] ?? {}
}

/** The same read, but the list holds a tenant of the test kind (the badge of the row). */
function installBadgeUseQueryMock(): void {
  askedFilters = []
  mockUseQuery.mockImplementation((opts: unknown) => {
    const { queryKey } = opts as { queryKey: readonly unknown[] }
    askedFilters.push((queryKey[2] ?? {}) as Record<string, unknown>)
    return {
      data: { items: [testTenant('trial-co')], next_cursor: null, count: 1 },
      isLoading: false,
      isError: false,
      error: null,
      refetch: vi.fn(),
    } as unknown as ReturnType<typeof useQuery>
  })
}

/** The current address bar of the rendered page. */
function LocationProbe(): React.ReactElement {
  const location = useLocation()
  return <span data-testid="location">{`${location.pathname}${location.search}`}</span>
}

function renderTenantsPage(initialUrl = '/admin/tenants', locale?: 'en' | 'ru' | 'kk'): void {
  renderWithAccess(
    <MemoryRouter initialEntries={[initialUrl]}>
      <TenantsPage locale={locale} />
      <LocationProbe />
    </MemoryRouter>,
    'platformAdmin',
  )
}

function statusFilter(label = 'Status'): HTMLSelectElement {
  return screen.getByLabelText(label) as HTMLSelectElement
}

function header(columnId: string): HTMLElement {
  return screen.getByTestId(`datatable-header-${columnId}`)
}

function locationText(): string {
  return screen.getByTestId('location').textContent ?? ''
}

/** The waits of this file tolerate a busy machine: the click state is deferred to the next macrotask
 *  (ISS-0662), and a loaded host can push it past the default budget of testing-library (1000 ms). The
 *  budget is the one the repository uses for a slow render (see stockNegativeBalance.test.tsx); the
 *  assertions are unchanged. */
const WAIT = { timeout: 10_000 }

beforeEach(() => {
  mockUseAuth.mockReturnValue({
    session: ADMIN_SESSION,
    isAuthenticated: true,
    isLoading: false,
    loginSource: null,
    login: vi.fn(),
    logout: vi.fn(),
    setSession: vi.fn(),
    switchTenant: vi.fn(),
    switchingToTenantSlug: null,
  })
})

afterEach(() => {
  cleanup()
  vi.clearAllMocks()
})

describe('SR-12 — the status filter of the Tenants screen', () => {
  it('reads the filter of the address bar and asks the server for that status', () => {
    installUseQueryMock()
    renderTenantsPage('/admin/tenants?status=inactive')

    expect(lastFilters().status).toBe('inactive')
    expect(statusFilter().value).toBe('inactive')
  })

  it('choosing a status asks the server for it and writes it into the address bar', async () => {
    installUseQueryMock()
    renderTenantsPage()

    expect(lastFilters().status).toBeUndefined()

    fireEvent.change(statusFilter(), { target: { value: 'active' } })

    await waitFor(() => {
      expect(lastFilters().status).toBe('active')
      expect(locationText()).toContain('status=active')
    }, WAIT)
  })

  it('choosing "All" drops the status from the request and from the address bar', async () => {
    installUseQueryMock()
    renderTenantsPage('/admin/tenants?status=active')

    expect(lastFilters().status).toBe('active')

    fireEvent.change(statusFilter(), { target: { value: '' } })

    // The address bar still holds the old status until the router's navigation commits, so the wait
    // covers the address bar too: before the commit it reads 'status=active' and the wait goes on.
    await waitFor(() => {
      expect(lastFilters().status).toBeUndefined()
      expect(locationText()).not.toContain('status=')
    }, WAIT)
  })

  it('an unknown status in the address bar is no filter (the server would refuse it with a 422)', () => {
    installUseQueryMock()
    renderTenantsPage('/admin/tenants?status=bogus')

    expect(lastFilters().status).toBeUndefined()
    expect(statusFilter().value).toBe('')
  })
})

describe('SR-12 — the sortable column headers of the Tenants screen', () => {
  it('reads the sort of the address bar and asks the server for that column and direction', () => {
    installUseQueryMock()
    renderTenantsPage('/admin/tenants?sort=display_name&direction=desc')

    expect(lastFilters().sort).toBe('display_name')
    expect(lastFilters().direction).toBe('desc')
  })

  it('the direction is sent only with a column (the server refuses a direction without a sort)', () => {
    installUseQueryMock()
    renderTenantsPage('/admin/tenants?direction=desc')

    expect(lastFilters().sort).toBeUndefined()
    expect(lastFilters().direction).toBeUndefined()
  })

  it('clicking a header asks for that column, ascending first', async () => {
    installUseQueryMock()
    renderTenantsPage()

    fireEvent.click(within(header('slug')).getByRole('button'))

    await waitFor(() => {
      expect(lastFilters().sort).toBe('slug')
      expect(lastFilters().direction).toBe('asc')
      expect(locationText()).toContain('sort=slug')
      expect(locationText()).toContain('direction=asc')
    }, WAIT)
  })

  it('clicking the same header again flips the direction, and another header starts ascending', async () => {
    installUseQueryMock()
    renderTenantsPage()

    fireEvent.click(within(header('slug')).getByRole('button'))
    // The SECOND click must reach the COMMITTED header: the direction of the next click is read from
    // the sort state of the header that owns the clicked handler, and that state is committed with the
    // DOM. The filters of the read only prove that the screen RENDERED with the new sort, so a click
    // taken right after them can still reach the previous header and send 'asc' again. The header's own
    // aria-sort changes only when the state is COMMITTED, so the wait looks at that.
    await waitFor(() => {
      expect(lastFilters().direction).toBe('asc')
      expect(header('slug')).toHaveAttribute('aria-sort', 'ascending')
    }, WAIT)

    fireEvent.click(within(header('slug')).getByRole('button'))
    await waitFor(() => {
      expect(lastFilters().direction).toBe('desc')
      expect(locationText()).toContain('direction=desc')
    }, WAIT)

    fireEvent.click(within(header('created')).getByRole('button'))
    await waitFor(() => {
      expect(lastFilters().sort).toBe('created')
      expect(lastFilters().direction).toBe('asc')
    }, WAIT)
  })

  it('every column of the table can be sorted: display name, slug, realm, status and created', async () => {
    installUseQueryMock()
    renderTenantsPage()

    for (const column of ['display_name', 'slug', 'idp_realm', 'status', 'created']) {
      fireEvent.click(within(header(column)).getByRole('button'))
      await waitFor(() => expect(lastFilters().sort, column).toBe(column), WAIT)
    }
  })

  it('the header of the sorted column shows the direction (aria-sort and the arrow)', () => {
    installUseQueryMock()
    renderTenantsPage('/admin/tenants?sort=slug&direction=desc')

    expect(header('slug')).toHaveAttribute('aria-sort', 'descending')
    expect(screen.getByTestId('datatable-sort-indicator-slug')).toBeInTheDocument()
    expect(header('created')).toHaveAttribute('aria-sort', 'none')
  })

  it('the rows keep the order of the server: the table does not sort them a second time', () => {
    installUseQueryMock()
    renderTenantsPage('/admin/tenants?sort=slug&direction=desc')

    const rows = screen.getAllByTestId('datatable-row')
    expect(rows).toHaveLength(2)
    expect(rows[0].textContent).toContain('Display tenant-a')
    expect(rows[1].textContent).toContain('Display tenant-b')
  })
})

describe('SR-12 — the filter and the sort start the listing at its first page', () => {
  it('changing the filter drops the cursor of the page', async () => {
    installPagedUseQueryMock()
    renderTenantsPage()

    // Page 2 of the listing.
    fireEvent.click(within(screen.getByTestId('pagination-next')).getByRole('button'))
    await waitFor(() => expect(lastFilters().cursor).toBe('cursor-2'), WAIT)

    // A new filter: the listing starts again at its first page.
    fireEvent.change(statusFilter(), { target: { value: 'active' } })
    await waitFor(() => expect(lastFilters().status).toBe('active'), WAIT)
    expect(lastFilters().cursor).toBeUndefined()
  })

  it('changing the sort drops the cursor of the page', async () => {
    installPagedUseQueryMock()
    renderTenantsPage()

    fireEvent.click(within(screen.getByTestId('pagination-next')).getByRole('button'))
    await waitFor(() => expect(lastFilters().cursor).toBe('cursor-2'), WAIT)

    fireEvent.click(within(header('slug')).getByRole('button'))
    await waitFor(() => expect(lastFilters().sort).toBe('slug'), WAIT)
    expect(lastFilters().cursor).toBeUndefined()
  })
})

describe('SR-12 — the texts of the filter and the headers are in the catalogues', () => {
  it('the Russian language shows the Russian texts of the filter and the headers', () => {
    installUseQueryMock()
    renderTenantsPage('/admin/tenants', 'ru')

    expect(screen.getByText('Организации')).toBeInTheDocument()
    expect(screen.getByLabelText('Статус')).toBeInTheDocument()
    expect(within(statusFilter('Статус')).getByText('Активные')).toBeInTheDocument()
    expect(header('display_name')).toHaveTextContent('Название')
    expect(header('idp_realm')).toHaveTextContent('Realm IDP')
    expect(header('created')).toHaveTextContent('Создан')
  })

  it('the Kazakh language shows the Kazakh texts of the filter and the headers', () => {
    installUseQueryMock()
    renderTenantsPage('/admin/tenants', 'kk')

    expect(screen.getByText('Ұйымдар')).toBeInTheDocument()
    expect(screen.getByLabelText('Күй')).toBeInTheDocument()
    expect(within(statusFilter('Күй')).getByText('Белсенділер')).toBeInTheDocument()
    expect(header('display_name')).toHaveTextContent('Атауы')
    expect(header('created')).toHaveTextContent('Жасалған')
  })

  it('the badge of the test kind is in the catalogue too (the Russian screen shows ТЕСТ)', () => {
    installBadgeUseQueryMock()
    renderTenantsPage('/admin/tenants', 'ru')

    expect(screen.getByTestId('tenant-type-badge-trial-co')).toHaveTextContent('ТЕСТ')
  })

  it('the badge of the test kind is in the catalogue too (the English screen shows TEST)', () => {
    installBadgeUseQueryMock()
    renderTenantsPage('/admin/tenants', 'en')

    expect(screen.getByTestId('tenant-type-badge-trial-co')).toHaveTextContent('TEST')
  })
})
