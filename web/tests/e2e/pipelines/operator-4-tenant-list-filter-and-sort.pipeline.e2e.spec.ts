/**
 * Pipeline: platform-operator-4-tenant-list-filter-and-sort (SR-12)
 *
 * Drives `test/fixtures/uat/scenarios/platform/operator-4-tenant-list-filter-and-sort.yaml`'s
 * `pipeline_test:` key (the UAT-RUNNER runs this spec for the scenario's `gui:` steps), against the
 * real screen SR-12 built: `web/src/pages/admin/tenants/TenantsPage.tsx` (the web task T-4478,
 * PR #5699), which is driven by the tenant list API of the backend task T-4477 (PR #5684):
 * `GET /api/v1/tenants` takes a `status` filter and a `sort` column with a `direction`, and says in
 * its answer which it applied. The screen never sorts the rows itself — the rows keep the order the
 * server sent (web/src/api/tenants.ts, the `applied` field of the answer).
 *
 * The scenario READS the list and WRITES NOTHING: no tenant is created, changed, deactivated or
 * purged, and every tenant it reads is a throw-away TEST tenant of the platform tenant (the row
 * carries the "TEST" badge; the platform's `tenant_type` defaults to "test",
 * lib/letflow/identity/tenant.ex:117). The owner decision D-261 (invented data only) and D-275
 * (throw-away tenants, QA only) are why the scenario touches no customer of its own.
 *
 * Five tests, one per acceptance-relevant outcome of the scenario:
 *   - EO-001: the screen of the tenants with the status filter and the sortable headers.
 *   - EO-002: the filter by status (the visible rows are of that status, the address carries it).
 *   - EO-003: the sort by the display name, both directions (the visible order follows the column).
 *   - EO-004: the sort by the slug, both directions (the visible order is the sorted order).
 *   - EO-005: the filter and the sort together, and the state of both survives a reload.
 *
 * HOW THE ORDER IS READ — the reference is the SERVER's answer, not a sort in the browser.
 * The screen shows the rows in the order the server sent them, so the reference of every order
 * check is the answer of the SAME query by the SAME platform administrator, and the check is that
 * the visible rows ARE the server's rows in the server's order. The browser must not re-sort them
 * for the check: the database sorts in the collation of its cluster (en_US.utf8) and the browser
 * sorts in ICU, and the two do not agree — they order "tenant-a" and "Tenant A" differently, and
 * "UAT-Tenant-1" and "UAT Tenant 10" differently (a browser re-sort would read a wrong order as a
 * failure). What the server sorted by is read from the `applied` field of its answer; the
 * server's own sort is proven by its own test
 * (test/letflow/routers/tenants_list_filter_sort_test.exs, the backend task T-4477).
 */

import { test, expect, type Page, type APIRequestContext } from '@playwright/test'
import { getKeycloakToken, loginWithToken, navigateSpa, authHeaders, shot } from '../pipeline'
import { assertServiceReadiness, resolveCredential } from '../helpers'

const API_BASE_URL = process.env.BPM_TEST_URL ?? 'http://127.0.0.1:4000'

/** The page size the screen asks for (web/src/pages/admin/tenants/TenantsPage.tsx, PAGE_SIZE). */
const PAGE_SIZE = 20

/** The columns the screen can sort by (web/src/pages/admin/tenants/TenantsPage.tsx, the columns). */
const SORTABLE_COLUMNS = ['slug', 'display_name', 'idp_realm', 'status', 'created'] as const

interface ApiTenant {
  slug: string
  display_name: string
  status: string
  tenant_type: string
}

/** What the server says it applied (the `applied` field of the answer of T-4477). */
interface Applied {
  status: string | null
  sort: string | null
  direction: 'asc' | 'desc' | null
}

/** The answer of the tenant list API: the rows in the order of the server, and what it applied. */
interface TenantListAnswer {
  items: ApiTenant[]
  applied?: Applied
  next_cursor: string | null
}

interface VisibleRow {
  slug: string
  status: string
  /** The name cell of the row: the badge, the name and the badge word again. */
  displayName: string
  /** The row carries the "TEST" badge of a throw-away test tenant. */
  testTenant: boolean
}

/** The answer of the server for a query, and the rows the screen shows for it. */
interface Order {
  answer: TenantListAnswer
  rows: VisibleRow[]
}

/** The token of the platform administrator (the seeded PLATFORM_ADMIN user of the QA login). */
async function platformAdminToken(request: APIRequestContext): Promise<string> {
  return getKeycloakToken(request, 'admin-user', resolveCredential('UAT_QA_ADMIN_PASSWORD', 'admin-pass'))
}

/** The answer of the tenant list API for the same query the screen sends. */
async function apiTenants(
  request: APIRequestContext,
  token: string,
  params: Record<string, string>,
): Promise<TenantListAnswer> {
  const query = new URLSearchParams({ page_size: String(PAGE_SIZE), ...params })
  const url = `${API_BASE_URL}/api/v1/tenants?${query.toString()}`
  const response = await request.get(url, { headers: authHeaders(token) })
  const raw = await response.text()
  expect(response.ok(), `GET ${url} answered ${response.status()}: ${raw.slice(0, 300)}`).toBeTruthy()
  const body = JSON.parse(raw) as Partial<TenantListAnswer>
  return { items: body.items ?? [], applied: body.applied, next_cursor: body.next_cursor ?? null }
}

/** The rows of the table as the user sees them, in the order they are shown. */
async function visibleRows(page: Page): Promise<VisibleRow[]> {
  const rows = page.locator('tr[data-testid="datatable-row"]')
  const count = await rows.count()
  const read: VisibleRow[] = []
  for (let i = 0; i < count; i++) {
    const row = rows.nth(i)
    const slug = (await row.locator('td[data-testid="datatable-cell-slug"]').innerText()).trim()
    const status = (await row.locator('td[data-testid="datatable-cell-status"]').innerText()).trim()
    const displayName = (await row.locator('td[data-testid="datatable-cell-display_name"]').innerText()).trim()
    const badge = await row.locator(`[data-testid="tenant-type-badge-${slug}"]`).count()
    read.push({ slug, status, displayName, testTenant: badge > 0 })
  }
  return read
}

/**
 * Wait until the screen shows the rows of the answer, in the order of the answer, and read them.
 *
 * The screen refetches on every filter and every sort, so the rows of the previous query are still
 * on the screen for a moment. The wait therefore compares the ORDER and not only the set of the
 * rows: a screen that still shows the previous order has not answered yet, and reading it then
 * would compare the old order with the new one.
 */
async function waitForServerOrder(page: Page, answer: TenantListAnswer): Promise<VisibleRow[]> {
  const wanted = answer.items.map((tenant) => tenant.slug).join(',')
  await expect
    .poll(
      async () => {
        const rows = await visibleRows(page)
        const shown = rows.map((row) => row.slug).join(',')
        if (shown === wanted) return 'the rows of the query'
        return `the rows are ${shown || 'none'}, the query answered ${wanted}`
      },
      { timeout: 20_000 },
    )
    .toBe('the rows of the query')
  return visibleRows(page)
}

/** The slugs of the visible rows, in the order they are shown. */
function slugsOf(rows: VisibleRow[]): string[] {
  return rows.map((row) => row.slug)
}

/**
 * The status the server answered for a tenant, in lower case.
 * The screen shows the status as a word of the runner's language (English by default: the browser
 * of the runner has no language set, so the UI language store falls back to `en`), so the word of
 * the screen is compared with the word of the server, case aside.
 */
function statusOf(answer: TenantListAnswer, slug: string): string {
  return (answer.items.find((tenant) => tenant.slug === slug)?.status ?? '').toLowerCase()
}

/** The display name the server answered for a tenant. */
function nameOf(answer: TenantListAnswer, slug: string): string {
  return (answer.items.find((tenant) => tenant.slug === slug)?.display_name ?? '').trim()
}

/**
 * The list under a filter of the status: the answer of the server and the rows of the screen.
 *
 * The filter narrows the list to the tenants of that status, and every row of the screen carries
 * the status word of the server.
 */
async function readFilteredOrder(
  page: Page,
  request: APIRequestContext,
  token: string,
  status: 'active' | 'inactive',
): Promise<Order> {
  const answer = await apiTenants(request, token, { status })
  expect(answer.applied?.status, 'the server applied the filter of the status').toBe(status)
  const rows = await waitForServerOrder(page, answer)
  expect(slugsOf(rows), 'the visible rows are the rows of the filter').toEqual(
    answer.items.map((tenant) => tenant.slug),
  )
  for (const row of rows) {
    expect(row.status.toLowerCase(), `the row ${row.slug} shows "${row.status}"`).toBe(
      statusOf(answer, row.slug),
    )
  }
  return { answer, rows }
}

/**
 * The list under a sort of a column: the answer of the server and the rows of the screen.
 *
 * The server says which column and which direction it applied, and the rows of the screen are its
 * rows in its order.
 */
async function readSortedOrder(
  page: Page,
  request: APIRequestContext,
  token: string,
  column: string,
  direction: 'asc' | 'desc',
): Promise<Order> {
  const answer = await apiTenants(request, token, { sort: column, direction })
  expect(answer.applied?.sort, 'the server sorted by this column').toBe(column)
  expect(answer.applied?.direction, 'the server sorted in this direction').toBe(direction)
  const rows = await waitForServerOrder(page, answer)
  expect(slugsOf(rows), 'the visible order is the order of the server').toEqual(
    answer.items.map((tenant) => tenant.slug),
  )
  return { answer, rows }
}

/**
 * The walk of a sortable column: the click on the header, the direction of the address bar, the
 * direction of the header of the screen, and the order of the screen against the order of the
 * server — in both directions.
 *
 * A click on a column that is not the sorted one starts ascending, and a click on the sorted column
 * flips the direction (web/src/components/ui/DataTable.tsx, handleHeaderClick).
 */
async function sortByColumn(
  page: Page,
  request: APIRequestContext,
  token: string,
  column: string,
  stepName: string,
): Promise<{ asc: Order; desc: Order }> {
  const header = page.locator(`[data-testid="datatable-header-${column}"]`)
  await expect(header).toHaveAttribute('aria-sort', 'none')

  // The first click sorts ascending.
  await header.locator('button').click()
  await page.waitForURL(
    (url) => url.searchParams.get('sort') === column && url.searchParams.get('direction') === 'asc',
    { timeout: 10_000 },
  )
  await expect(header).toHaveAttribute('aria-sort', 'ascending')
  const asc = await readSortedOrder(page, request, token, column, 'asc')
  await shot(page, 'tenant-list-filter-and-sort', `${stepName}-ascending`)

  // The second click flips the direction.
  await header.locator('button').click()
  await page.waitForURL(
    (url) => url.searchParams.get('sort') === column && url.searchParams.get('direction') === 'desc',
    { timeout: 10_000 },
  )
  await expect(header).toHaveAttribute('aria-sort', 'descending')
  const desc = await readSortedOrder(page, request, token, column, 'desc')
  await shot(page, 'tenant-list-filter-and-sort', `${stepName}-descending`)

  // The two directions give two different orders: the sort took effect.
  expect(
    slugsOf(desc.rows),
    'the descending order is not the ascending order: the sort took effect',
  ).not.toEqual(slugsOf(asc.rows))
  // When the whole list is on one page, the descending order is the ascending order the other way
  // round: the server breaks the ties of the column with the id, and the id breaks them the other
  // way round in the other direction.
  if (asc.answer.next_cursor === null && desc.answer.next_cursor === null) {
    expect(
      slugsOf(desc.rows),
      'the descending order is the ascending order the other way round',
    ).toEqual([...slugsOf(asc.rows)].reverse())
  }
  return { asc, desc }
}

test.describe('Pipeline: platform-operator-4-tenant-list-filter-and-sort (SR-12)', () => {
  let token = ''

  test.beforeEach(async ({ request }) => {
    await assertServiceReadiness(request, API_BASE_URL)
    token = await platformAdminToken(request)
  })

  // ── EO-001 ─────────────────────────────────────────────────────────────────────

  test('EO-001: the tenants screen shows the list with the status filter and the sortable headers', async ({ page }) => {
    await loginWithToken(page, token)
    await navigateSpa(page, '/admin/tenants')

    await expect(page.locator('[data-testid="tenants-page"]')).toBeVisible({ timeout: 15_000 })
    await expect(page.locator('[data-testid="tenants-table"]')).toBeVisible()

    // The filter offers every status of the list.
    const filter = page.locator('select[name="tenant-status"]')
    await expect(filter).toBeVisible()
    await expect(filter.locator('option')).toHaveCount(3)

    // Every sortable column starts unsorted.
    for (const column of SORTABLE_COLUMNS) {
      await expect(page.locator(`[data-testid="datatable-header-${column}"]`)).toHaveAttribute(
        'aria-sort',
        'none',
      )
    }

    // Every tenant of the platform list is a throw-away TEST tenant: the scenario reads test
    // tenants only, and the badge of the row is the screen's own word for it.
    const rows = await visibleRows(page)
    expect(rows.length, 'the platform list holds tenants').toBeGreaterThan(0)
    for (const row of rows) {
      expect(
        row.testTenant,
        `the tenant ${row.slug} is not a TEST tenant: the scenario reads throw-away test tenants only`,
      ).toBe(true)
    }

    await shot(page, 'tenant-list-filter-and-sort', 'eo001-screen')
  })

  // ── EO-002 ─────────────────────────────────────────────────────────────────────

  test('EO-002: the filter by status narrows the list and stays in the address', async ({ page, request }) => {
    await loginWithToken(page, token)
    await navigateSpa(page, '/admin/tenants')
    await expect(page.locator('[data-testid="tenants-table"]')).toBeVisible()

    const filter = page.locator('select[name="tenant-status"]')

    // Active: the address carries the filter and every visible row is active.
    await filter.selectOption('active')
    await page.waitForURL((url) => url.searchParams.get('status') === 'active', { timeout: 10_000 })
    await readFilteredOrder(page, request, token, 'active')
    await shot(page, 'tenant-list-filter-and-sort', 'eo002-filter-active')

    // Inactive: the same, the other way.
    await filter.selectOption('inactive')
    await page.waitForURL((url) => url.searchParams.get('status') === 'inactive', { timeout: 10_000 })
    await readFilteredOrder(page, request, token, 'inactive')
    await shot(page, 'tenant-list-filter-and-sort', 'eo002-filter-inactive')
  })

  // ── EO-003 ─────────────────────────────────────────────────────────────────────

  test('EO-003: a click on the display name header sorts the list in both directions', async ({ page, request }) => {
    await loginWithToken(page, token)
    await navigateSpa(page, '/admin/tenants')
    await expect(page.locator('[data-testid="tenants-table"]')).toBeVisible()

    const { asc, desc } = await sortByColumn(page, request, token, 'display_name', 'eo003-display-name')

    // Every row shows the display name the server gave it, in the order the server gave.
    for (const row of asc.rows) {
      expect(row.displayName, `the row ${row.slug} shows its display name`).toContain(
        nameOf(asc.answer, row.slug),
      )
    }
    for (const row of desc.rows) {
      expect(row.displayName, `the row ${row.slug} shows its display name`).toContain(
        nameOf(desc.answer, row.slug),
      )
    }
  })

  // ── EO-004 ─────────────────────────────────────────────────────────────────────

  test('EO-004: a click on the slug header sorts the list in both directions', async ({ page, request }) => {
    await loginWithToken(page, token)
    await navigateSpa(page, '/admin/tenants')
    await expect(page.locator('[data-testid="tenants-table"]')).toBeVisible()

    // The slug of a tenant is unique, so the order of the slugs is the sorted order itself.
    await sortByColumn(page, request, token, 'slug', 'eo004-slug')
  })

  // ── EO-005 ─────────────────────────────────────────────────────────────────────

  test('EO-005: the filter and the sort together, and the state of both survives a reload', async ({ page, request }) => {
    await loginWithToken(page, token)
    await navigateSpa(page, '/admin/tenants?status=active&sort=slug&direction=desc')
    await expect(page.locator('[data-testid="tenants-table"]')).toBeVisible({ timeout: 15_000 })

    // The state of the address is the state of the screen.
    await expect(page.locator('select[name="tenant-status"]')).toHaveValue('active')
    await expect(page.locator('[data-testid="datatable-header-slug"]')).toHaveAttribute(
      'aria-sort',
      'descending',
    )

    const answer = await apiTenants(request, token, { status: 'active', sort: 'slug', direction: 'desc' })
    expect(answer.applied?.status, 'the server applied the filter of the status').toBe('active')
    expect(answer.applied?.sort, 'the server sorted by the slug').toBe('slug')
    expect(answer.applied?.direction, 'the server sorted in this direction').toBe('desc')
    const rows = await waitForServerOrder(page, answer)
    expect(slugsOf(rows), 'the visible order follows the slug, descending').toEqual(
      answer.items.map((tenant) => tenant.slug),
    )
    for (const row of rows) {
      expect(row.status.toLowerCase(), `the row ${row.slug} shows "${row.status}"`).toBe(
        statusOf(answer, row.slug),
      )
    }

    await shot(page, 'tenant-list-filter-and-sort', 'eo005-filter-and-sort')

    // The state survives a reload: the address is the state, and the screen reads it back.
    await page.reload({ waitUntil: 'domcontentloaded' })
    await expect(page.locator('select[name="tenant-status"]')).toHaveValue('active', { timeout: 15_000 })
    await expect(page.locator('[data-testid="datatable-header-slug"]')).toHaveAttribute(
      'aria-sort',
      'descending',
      { timeout: 15_000 },
    )
    // The table is rendered only when the answer of the server is there, so its visibility is the
    // sign that the rows of the reloaded screen are the rows of the query.
    await expect(page.locator('[data-testid="tenants-table"]')).toBeVisible({ timeout: 15_000 })
    const url = new URL(page.url())
    expect(url.searchParams.get('status')).toBe('active')
    expect(url.searchParams.get('sort')).toBe('slug')
    expect(url.searchParams.get('direction')).toBe('desc')

    const reloaded = await visibleRows(page)
    expect(slugsOf(reloaded), 'the visible order follows the slug, descending, after the reload').toEqual(
      answer.items.map((tenant) => tenant.slug),
    )
  })
})
