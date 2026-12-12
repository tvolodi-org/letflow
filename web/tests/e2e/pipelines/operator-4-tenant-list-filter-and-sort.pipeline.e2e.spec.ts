/**
 * Pipeline: platform-operator-4-tenant-list-filter-and-sort (SR-12)
 *
 * Drives `test/fixtures/uat/scenarios/platform/operator-4-tenant-list-filter-and-sort.yaml`'s
 * `pipeline_test:` key for UAT-RUNNER, against the real screen SR-12 built:
 * `web/src/pages/admin/tenants/TenantsPage.tsx` (the web task T-4478, PR #5699), which is driven by
 * the tenant list API of the backend task T-4477 (PR #5684): `GET /api/v1/tenants` takes a `status`
 * filter and a `sort` column with a `direction`, and says in its answer which it applied. The screen
 * never sorts the rows itself — the server sends them in the order (web/src/api/tenants.ts, the
 * `applied` field of the answer).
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
 * The visible order is read from the screen (the rows of the table) and compared with the answer of
 * the same query by the same platform administrator (the rows the server sent). Two checks together:
 * the set of the visible rows is the set of the server's rows (the screen shows the list of the
 * query, not another one), and the order of the visible rows follows the sorted column (the sort is
 * really applied, not only carried in the address).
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

interface VisibleRow {
  slug: string
  status: string
  /** The row carries the "TEST" badge of a throw-away test tenant. */
  testTenant: boolean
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
): Promise<ApiTenant[]> {
  const query = new URLSearchParams({ page_size: String(PAGE_SIZE), ...params })
  const url = `${API_BASE_URL}/api/v1/tenants?${query.toString()}`
  const response = await request.get(url, { headers: authHeaders(token) })
  const raw = await response.text()
  expect(response.ok(), `GET ${url} answered ${response.status()}: ${raw.slice(0, 300)}`).toBeTruthy()
  const body = JSON.parse(raw) as { items?: ApiTenant[] }
  return body.items ?? []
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
    const badge = await row.locator(`[data-testid="tenant-type-badge-${slug}"]`).count()
    read.push({ slug, status, testTenant: badge > 0 })
  }
  return read
}

/**
 * Wait until the screen shows the rows of the query the server answers, in the order that query
 * asked for, and read them.
 *
 * The screen refetches on every filter and every sort, so the rows of the previous query are still
 * on the screen for a moment. The wait therefore checks the ORDER as well as the set of the rows:
 * a screen that still shows the previous order has not answered yet, and reading it then would
 * compare the old order with the new one. `ordered` says whether the visible order is the one the
 * query asked for (the rows of a filter keep the server's order, so the filter passes `() => true`).
 */
async function waitForRowsOfQuery(
  page: Page,
  expected: ApiTenant[],
  ordered: (rows: VisibleRow[]) => boolean,
): Promise<VisibleRow[]> {
  const wanted = expected.map((tenant) => tenant.slug).sort().join(',')
  await expect
    .poll(
      async () => {
        const rows = await visibleRows(page)
        const shown = rows.map((row) => row.slug).sort().join(',')
        if (shown !== wanted) return `the rows are ${shown || 'none'}, the query answered ${wanted}`
        return ordered(rows) ? 'the rows of the query' : 'the rows are in the previous order'
      },
      { timeout: 20_000 },
    )
    .toBe('the rows of the query')
  return visibleRows(page)
}

/** The names of the visible rows, read from the server's answer (the values the screen shows). */
function namesOf(rows: VisibleRow[], tenants: ApiTenant[]): string[] {
  return rows.map((row) => tenants.find((tenant) => tenant.slug === row.slug)?.display_name ?? '')
}

/** The comparison of two names the way the database orders them (en_US.utf8: the case does not decide). */
function byName(a: string, b: string): number {
  return a.localeCompare(b, 'en', { sensitivity: 'base' })
}

/** Whether the values run in the order the comparison gives (equal values may sit in any order). */
function sortedBy(values: string[], compare: (a: string, b: string) => number): boolean {
  return values.every((value, index) => index === 0 || compare(values[index - 1], value) <= 0)
}

/** The comparison of two slugs the way the database orders them. */
function bySlug(a: string, b: string): number {
  return a.localeCompare(b, 'en', { sensitivity: 'base' })
}

/**
 * The status the server answered for a tenant, in lower case.
 * The screen shows the status as a word of the runner's language (English by default: the browser
 * of the runner has no language set, so the UI language store falls back to `en`), so the word of
 * the screen is compared with the word of the server, case aside.
 */
function statusOf(tenants: ApiTenant[], slug: string): string {
  return (tenants.find((tenant) => tenant.slug === slug)?.status ?? '').toLowerCase()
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

    const activeApi = await apiTenants(request, token, { status: 'active' })
    const activeRows = await waitForRowsOfQuery(page, activeApi, () => true)
    for (const row of activeRows) {
      expect(row.status.toLowerCase(), `the row ${row.slug} shows "${row.status}"`).toBe(
        statusOf(activeApi, row.slug),
      )
    }

    await shot(page, 'tenant-list-filter-and-sort', 'eo002-filter-active')

    // Inactive: the same, the other way.
    await filter.selectOption('inactive')
    await page.waitForURL((url) => url.searchParams.get('status') === 'inactive', { timeout: 10_000 })

    const inactiveApi = await apiTenants(request, token, { status: 'inactive' })
    const inactiveRows = await waitForRowsOfQuery(page, inactiveApi, () => true)
    for (const row of inactiveRows) {
      expect(row.status.toLowerCase(), `the row ${row.slug} shows "${row.status}"`).toBe(
        statusOf(inactiveApi, row.slug),
      )
    }

    await shot(page, 'tenant-list-filter-and-sort', 'eo002-filter-inactive')
  })

  // ── EO-003 ─────────────────────────────────────────────────────────────────────

  test('EO-003: a click on the display name header sorts the list in both directions', async ({ page, request }) => {
    await loginWithToken(page, token)
    await navigateSpa(page, '/admin/tenants')
    await expect(page.locator('[data-testid="tenants-table"]')).toBeVisible()

    const header = page.locator('[data-testid="datatable-header-display_name"]')
    await expect(header).toHaveAttribute('aria-sort', 'none')

    // The first click sorts ascending.
    await header.locator('button').click()
    await page.waitForURL(
      (url) =>
        url.searchParams.get('sort') === 'display_name' &&
        url.searchParams.get('direction') === 'asc',
      { timeout: 10_000 },
    )
    await expect(header).toHaveAttribute('aria-sort', 'ascending')

    const ascApi = await apiTenants(request, token, { sort: 'display_name', direction: 'asc' })
    const ascRows = await waitForRowsOfQuery(page, ascApi, (rows) =>
      sortedBy(namesOf(rows, ascApi), byName),
    )
    const ascNames = namesOf(ascRows, ascApi)
    expect(
      ascNames,
      'the visible order follows the display name, ascending',
    ).toEqual([...ascNames].sort(byName))

    await shot(page, 'tenant-list-filter-and-sort', 'eo003-display-name-ascending')

    // The second click flips the direction.
    await header.locator('button').click()
    await page.waitForURL(
      (url) =>
        url.searchParams.get('sort') === 'display_name' &&
        url.searchParams.get('direction') === 'desc',
      { timeout: 10_000 },
    )
    await expect(header).toHaveAttribute('aria-sort', 'descending')

    const descApi = await apiTenants(request, token, { sort: 'display_name', direction: 'desc' })
    const descRows = await waitForRowsOfQuery(page, descApi, (rows) =>
      sortedBy(namesOf(rows, descApi), (a, b) => byName(b, a)),
    )
    const descNames = namesOf(descRows, descApi)
    // The order of the names, not their places: two customers may carry the same display name, and
    // the order of the ties is the server's business, not the screen's.
    expect(
      sortedBy(descNames, (a, b) => byName(b, a)),
      `the visible order follows the display name, descending: ${descNames.join(' | ')}`,
    ).toBe(true)

    await shot(page, 'tenant-list-filter-and-sort', 'eo003-display-name-descending')
  })

  // ── EO-004 ─────────────────────────────────────────────────────────────────────

  test('EO-004: a click on the slug header sorts the list in both directions', async ({ page, request }) => {
    await loginWithToken(page, token)
    await navigateSpa(page, '/admin/tenants')
    await expect(page.locator('[data-testid="tenants-table"]')).toBeVisible()

    const header = page.locator('[data-testid="datatable-header-slug"]')
    await expect(header).toHaveAttribute('aria-sort', 'none')

    // The first click sorts ascending. The slug of a tenant is unique, so the order of the visible
    // slugs is the sorted order itself -- the check needs no other list to compare with.
    await header.locator('button').click()
    await page.waitForURL(
      (url) => url.searchParams.get('sort') === 'slug' && url.searchParams.get('direction') === 'asc',
      { timeout: 10_000 },
    )
    await expect(header).toHaveAttribute('aria-sort', 'ascending')

    const ascApi = await apiTenants(request, token, { sort: 'slug', direction: 'asc' })
    const ascRows = await waitForRowsOfQuery(page, ascApi, (rows) =>
      sortedBy(rows.map((row) => row.slug), bySlug),
    )
    const ascSlugs = ascRows.map((row) => row.slug)
    expect(ascSlugs, 'the visible order follows the slug, ascending').toEqual([...ascSlugs].sort())

    await shot(page, 'tenant-list-filter-and-sort', 'eo004-slug-ascending')

    // The second click flips the direction, and the order is the reverse of the first one.
    await header.locator('button').click()
    await page.waitForURL(
      (url) => url.searchParams.get('sort') === 'slug' && url.searchParams.get('direction') === 'desc',
      { timeout: 10_000 },
    )
    await expect(header).toHaveAttribute('aria-sort', 'descending')

    const descApi = await apiTenants(request, token, { sort: 'slug', direction: 'desc' })
    const descRows = await waitForRowsOfQuery(page, descApi, (rows) =>
      sortedBy(rows.map((row) => row.slug), (a, b) => bySlug(b, a)),
    )
    const descSlugs = descRows.map((row) => row.slug)
    expect(descSlugs, 'the visible order follows the slug, descending').toEqual(
      [...descSlugs].sort().reverse(),
    )
    expect(descSlugs, 'the descending order is the reverse of the ascending one').toEqual(
      [...ascSlugs].reverse(),
    )

    await shot(page, 'tenant-list-filter-and-sort', 'eo004-slug-descending')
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

    const activeApi = await apiTenants(request, token, { status: 'active', sort: 'slug', direction: 'desc' })
    const rows = await waitForRowsOfQuery(page, activeApi, (visible) =>
      sortedBy(visible.map((row) => row.slug), (a, b) => bySlug(b, a)),
    )
    for (const row of rows) {
      expect(row.status.toLowerCase(), `the row ${row.slug} shows "${row.status}"`).toBe(
        statusOf(activeApi, row.slug),
      )
    }
    const slugs = rows.map((row) => row.slug)
    expect(slugs, 'the visible order follows the slug, descending').toEqual([...slugs].sort().reverse())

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
    const reloadedSlugs = reloaded.map((row) => row.slug)
    expect(reloadedSlugs, 'the visible order follows the slug, descending, after the reload').toEqual(
      [...reloadedSlugs].sort().reverse(),
    )
  })
})
