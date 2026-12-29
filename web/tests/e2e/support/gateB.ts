/**
 * Shared helpers of the GATE B browser specs (gate-b-stock, gate-b-relogin). Everything comes from the environment so the
 * same specs run against the local CI stack and against QA:
 *   E2E_BASE_URL (web, default http://127.0.0.1:4173)   E2E_REALM (optional ?realm= for hosts that need it)
 *   E2E_ADMIN_USER / E2E_ADMIN_PASSWORD                 E2E_ADMIN2_USER / E2E_ADMIN2_PASSWORD (second approver)
 *   E2E_RUN_TAG (default e2e<timestamp>)                E2E_SHOTS_DIR (default test-results/gate-b-shots)
 * No credential has a default here; the CI stack script writes its throwaway ones into the environment.
 */
import { expect, type Locator, type Page } from '@playwright/test'
import { mkdirSync } from 'node:fs'

export const ENV = {
  admin: process.env.E2E_ADMIN_USER ?? '',
  adminPw: process.env.E2E_ADMIN_PASSWORD ?? '',
  admin2: process.env.E2E_ADMIN2_USER ?? '',
  admin2Pw: process.env.E2E_ADMIN2_PASSWORD ?? '',
  realm: process.env.E2E_REALM ?? '',
  runTag: process.env.E2E_RUN_TAG ?? `e2e${Date.now().toString(36)}`,
  shotsDir: process.env.E2E_SHOTS_DIR ?? 'test-results/gate-b-shots',
}

const ENV_BASE = process.env.E2E_BASE_URL ?? 'http://127.0.0.1:4173'

export const SKIP_REASON = 'E2E_ADMIN_USER / E2E_ADMIN_PASSWORD are not set (no stack to run against)'
export const hasAdmin = ENV.admin !== '' && ENV.adminPw !== ''

/** Sign in through the real Keycloak hosted login page and wait for the app shell. */
export async function signIn(page: Page, user: string, password: string): Promise<void> {
  await page.goto(ENV.realm ? `/?realm=${encodeURIComponent(ENV.realm)}` : '/', { waitUntil: 'domcontentloaded' })
  const appOrigin = new URL(page.url()).origin
  await page.waitForURL((url) => url.origin !== appOrigin, { timeout: 30_000 })
  await page.fill('#username', user)
  await page.fill('#password', password)
  await Promise.all([
    page.waitForURL((url) => url.origin === appOrigin, { timeout: 30_000 }),
    page.locator('#kc-login, input[type="submit"]').first().click(),
  ])
  await expect(page.locator('#main-content')).toBeVisible({ timeout: 30_000 })
}

/** Set the saved language and theme (same keys as the app: lf-locale, lf-theme) and reload so they apply. */
export async function setPrefs(page: Page, prefs: { lang?: 'en' | 'ru' | 'kk'; theme?: 'light' | 'dark' }): Promise<void> {
  await page.evaluate((p) => {
    if (p.lang) window.localStorage.setItem('lf-locale', p.lang)
    if (p.theme) window.localStorage.setItem('lf-theme', p.theme)
  }, prefs)
  // A full reload of a deep link lands on "/" in the CI stack (see openRoute; run 43659812445, G5 showed the
  // dashboard): remember the route and move back to it inside the SPA once the shell is up.
  const here = page.url()
  await page.reload({ waitUntil: 'domcontentloaded' })
  await expect(page.locator('#main-content')).toBeVisible({ timeout: 30_000 })
  await openRoute(page, here)
}

/**
 * Open a route (a path, or a full URL of the app) of the SPA inside the signed-in session.
 * A full load of a deep link loses its path when no realm slug is resolvable (the CI stack sets none; buildRedirectArgs
 * then drops the OIDC state and the callback lands on "/", T-1736). So: when the shell is already up, move inside the
 * SPA (pushState plus a popstate, which the router listens to) without any reload; for the first open, load once, and if
 * the path was lost, move inside the SPA the same way. Every deep link of the specs goes through here.
 */
export async function openRoute(page: Page, path: string): Promise<void> {
  const base = page.url() === 'about:blank' ? ENV_BASE : page.url()
  const target = new URL(path, base)
  const rel = `${target.pathname}${target.search}${target.hash}`
  const shellUp = page.url() !== 'about:blank' && new URL(page.url()).origin === target.origin
    && (await page.locator('#main-content').isVisible())
  if (!shellUp) {
    await page.goto(rel, { waitUntil: 'domcontentloaded' })
    await expect(page.locator('#main-content')).toBeVisible({ timeout: 30_000 })
    try {
      await page.waitForURL((url) => url.pathname === target.pathname, { timeout: 8_000 })
      return
    } catch {
      // landed on the dashboard: continue inside the SPA
    }
  }
  await page.evaluate((to) => {
    window.history.pushState({}, '', to)
    window.dispatchEvent(new PopStateEvent('popstate', { state: {} }))
  }, rel)
  await expect(page).toHaveURL((url) => url.pathname === target.pathname)
}

/**
 * Pick an option of a native select by (part of) its text; no text = the first real option.
 *
 * The stock family draws the shared search-and-choose picker of REQ-964 instead of a native list,
 * so the helper drives BOTH: a native select by `selectOption`, the picker the way a user drives it
 * (the term is typed into the field and the option of the list is clicked). The families that have
 * not been migrated yet (the assets form, the count order form, the filters of the balances) keep
 * their native lists, so the helper reads the control it is given and picks the way that control
 * is driven. The record that is chosen is the same one in both: the first option that carries the
 * text.
 */
export async function choose(select: Locator, text?: string): Promise<void> {
  await expect(select).toBeVisible()
  if ((await select.getAttribute('role')) === 'combobox') return chooseInPicker(select, text)
  if (text) {
    // options load asynchronously (pickers read the first 200 records): wait for the one we want
    await expect(select.locator('option', { hasText: text }).first()).toBeAttached({ timeout: 20_000 })
    const label = await select.locator('option', { hasText: text }).first().textContent()
    await select.selectOption({ label: label ?? text })
    return
  }
  await expect.poll(async () => select.locator('option').count(), { timeout: 20_000 }).toBeGreaterThan(1)
  const value = await select.locator('option:not([value=""])').first().getAttribute('value')
  await select.selectOption(value ?? '')
}

/**
 * Choose a record in the shared picker of REQ-964: the term is typed into the field and the option
 * of the list is clicked.
 *
 * The list of the picker stands in a portal at the end of the body, so the option is NOT inside the
 * field: it is found by the test id of the picker (`<picker>-option-<id>`), which the field carries
 * (`<picker>-input`). The list opens when the field takes the focus and closes when a record is
 * chosen: the closing list is the proof that the record was chosen.
 */
async function chooseInPicker(input: Locator, text?: string): Promise<void> {
  const page = input.page()
  const testId = await input.getAttribute('data-testid')
  const picker = (testId ?? 'ref-picker').replace(/-input$/, '')
  await input.click()
  if (text !== undefined) await input.fill(text)
  const options = page.locator(`[data-testid^="${picker}-option-"]`)
  const wanted = text === undefined ? options.first() : options.filter({ hasText: text }).first()
  await expect(wanted).toBeVisible({ timeout: 20_000 })
  await wanted.click()
  // The list closes when the record is chosen: the pick landed.
  await expect(page.locator(`[data-testid="${picker}-pop"]`)).toHaveCount(0, { timeout: 10_000 })
}

export function shotPath(name: string): string {
  mkdirSync(ENV.shotsDir, { recursive: true })
  return `${ENV.shotsDir}/${name}.png`
}

/** Local `YYYY-MM-DDTHH:mm` offset from now by `hours` (value of a datetime-local input). */
export function localDateTime(hours: number): string {
  const d = new Date(Date.now() + hours * 3_600_000)
  const p = (n: number) => String(n).padStart(2, '0')
  return `${d.getFullYear()}-${p(d.getMonth() + 1)}-${p(d.getDate())}T${p(d.getHours())}:${p(d.getMinutes())}`
}

/** Per-role accounts of the sidebar walk (nav-role-walk.e2e.spec.ts, T-1522); each live test skips when its pair is unset. */
export const ROLE_ENV = {
  storekeeper: { user: process.env.E2E_STOREKEEPER_USER ?? '', pw: process.env.E2E_STOREKEEPER_PASSWORD ?? '' },
  worker: { user: process.env.E2E_WORKER_USER ?? '', pw: process.env.E2E_WORKER_PASSWORD ?? '' },
  scoped: { user: process.env.E2E_SCOPED_USER ?? '', pw: process.env.E2E_SCOPED_PASSWORD ?? '' },
}

/** The document number from the header card: the value of its first row (the "Number" row, same on the stock and asset
 *  screens). A draft has NO number (the gap-free number is allocated at Issue), so call this after `issueDocument`; it
 *  throws on an empty or placeholder value instead of returning '' or a word picked from another row (T-1964). */
export async function headerNumber(p: Page): Promise<string> {
  const value = (await p.getByTestId('document-header').locator('dd').first().innerText()).trim()
  if (!/^[A-Z]{1,6}[-/]?\d[\w-]*$/.test(value)) {
    throw new Error(`the header has no document number yet (got "${value}"): read it after the document is issued`)
  }
  return value
}

/** Read the issued count number from its record title, excluding the adjacent status. */
export async function countOrderNumber(p: Page): Promise<string> {
  const heading = p.locator('.lf-doc__id').getByRole('heading')
  await expect(heading).toHaveText(/^[A-Z]+-[\d-]+$/)
  return (await heading.innerText()).trim()
}

/** Fill a date-and-time field (`DateTimeField`: two inputs "<label>, date" and "<label>, time") from a local
 *  `YYYY-MM-DDTHH:mm` value (English UI date format). `getByLabel(label)` alone matches four elements (strict mode). */
export async function fillDateTime(scope: Page | Locator, label: string, local: string): Promise<void> {
  const [date, time] = local.split('T')
  await scope.getByLabel(`${label}, date`, { exact: true }).fill(date)
  await scope.getByLabel(`${label}, time`, { exact: true }).fill(time)
}

export async function saveDocument(p: Page): Promise<void> {
  await p.getByRole('button', { name: 'Save draft' }).click()
  await expect(p.getByTestId('document-header')).toBeVisible({ timeout: 30_000 })
  await expect(p.getByTestId('document-actions')).toBeVisible()
}

/** Add a stock line through the editor's current responsive mode. */
export async function addStockLine(p: Page, fill: (fields: Locator) => Promise<void>): Promise<void> {
  await p.getByRole('button', { name: 'Add line', exact: true }).click()
  const editor = p.getByTestId('lines-editor')
  const fields = editor.locator(':is([data-testid="line-editor-row"], .lf-le__form):visible').last()
  await expect(fields).toBeVisible()
  await fill(fields)
  // Row gives Lines a narrower panel even on desktop. Form mode keeps an unsaved draft until this button is used.
  if (await editor.getAttribute('data-mode') === 'form') {
    await fields.getByRole('button', { name: 'Save and close', exact: true }).click()
    await expect(editor.locator('.lf-le__form')).toHaveCount(0)
  }
}

export async function issueDocument(p: Page): Promise<void> {
  await p.getByTestId('document-actions').getByRole('button', { name: 'Issue', exact: true }).click()
  await p.getByRole('dialog').getByRole('button', { name: 'Issue', exact: true }).click()
  await expect(p.locator('.lf-doc__id')).toContainText(/Issued|Posted/i, { timeout: 30_000 })
}

/** T-3626: a stock document an administrator may post is posted by ONE tap (Post + confirm); Issue is hidden there.
 *  Returns 'posted' on that path and 'issued' where the Issue button still exists (four-eyes ON, opening balance). */
export async function issueOrPostDocument(p: Page): Promise<'posted' | 'issued'> {
  const bar = p.getByTestId('document-actions')
  const post = bar.getByRole('button', { name: 'Post', exact: true })
  const issue = bar.getByRole('button', { name: 'Issue', exact: true })
  await expect(post.or(issue).first()).toBeVisible({ timeout: 20_000 })
  if (await post.isVisible()) {
    await post.click()
    await p.getByRole('dialog').getByRole('button', { name: 'Post', exact: true }).click()
    // The server may issue without posting (outcome issued_not_posted, e.g. the post task waits for another person):
    // the document then stays Issued and the caller finishes it the two-step way.
    const id = p.locator('.lf-doc__id')
    await expect(id).toContainText(/Posted|Issued/i, { timeout: 30_000 })
    return /Posted/i.test((await id.textContent()) ?? '') ? 'posted' : 'issued'
  }
  await issueDocument(p)
  return 'issued'
}

/** Claim then complete the task row that matches `hint` (document number or item name). */
export async function claimAndComplete(p: Page, hint: string): Promise<void> {
  // The approval task of a freshly issued document is created after the issue call returns, so it can be missing from
  // the first load of the list. Wait (reloading) for the row of THIS document; never fall back to the first row: that is
  // another document's task, and completing it leaves this one unposted.
  const own = p.getByTestId('task-row').filter({ hasText: hint })
  await expect(async () => {
    await openRoute(p, '/tasks')
    await expect(own.first()).toBeVisible({ timeout: 5_000 })
  }).toPass({ timeout: 60_000, intervals: [1_000, 2_000, 4_000] })
  await own.first().click()
  await expect(p.getByTestId('task-detail-panel')).toBeVisible()
  const claim = p.getByTestId('task-claim-button')
  const complete = p.getByTestId('task-complete-button')
  // Wait until the panel shows one of the two buttons: a one-shot isVisible() ran before Claim rendered and skipped the
  // claim, so Complete never appeared (CI run 43657586709, P1 and G2).
  await expect(claim.or(complete).first()).toBeVisible({ timeout: 20_000 })
  if (await claim.isVisible()) await claim.click()
  // R11: Complete appears after the claim
  await expect(complete).toBeVisible({ timeout: 20_000 })
  const done = p.waitForResponse(r => r.request().method() === 'POST' && /complete/.test(r.url()) && r.ok(), { timeout: 30_000 })
  await complete.click()
  // Wait for the completion to reach the server before the caller navigates away (a cancelled request leaves it open).
  await done
}
