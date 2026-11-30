/** T-3423 (pilot, step A6 of the UAT scenario BP-PLATFORM-01): on a real build (QA) a signed-in platform
 *  administrator finds the server-driven Start entry of platform.register_tenant in the side menu ("Register tenant",
 *  group Platform: definition_v4.ex @entry), clicks it, the first task (tenant_data, the start form) opens with its
 *  fields, and the administrator CANCELS it, so the instance ends CANCELLED and NO tenant and NO realm are made.
 *  The old URL /admin/onboarding/new redirects to the same Start entry while the entry is in the menu (T-3403).
 *
 *  The UAT runner cannot drive a browser. This spec needs a saved browser state (the identity provider's session
 *  cookies of a platform administrator), so it runs only when the operator gives one:
 *
 *    QA_STORAGE_STATE=/abs/path/state.json E2E_NO_WEBSERVER=1 \
 *      npx playwright test tests/e2e/pilot-register-tenant-start-qa.e2e.spec.ts --config=playwright.config.ts
 *
 *  QA_BASE_URL is the app (default https://qa.bizdala.com). QA_REALM (optional) is the company code of the platform
 *  tenant, added as ?realm= when the host alone does not lead to its sign-in.
 *  Without QA_STORAGE_STATE the spec is skipped. It also holds with the v4 seed ON only
 *  (LETFLOW_SEED_REGISTER_TENANT_V4=true): when the server's menu carries no entry of the process it is skipped.
 *  It never completes the task. NO CI JOB RUNS THIS SPEC (the stock e2e job runs a fixed list of specs).
 */
import { expect, test, type APIRequestContext, type Page } from '@playwright/test'

const state = process.env.QA_STORAGE_STATE
const base = process.env.QA_BASE_URL || 'https://qa.bizdala.com'
const realm = process.env.QA_REALM

const PROCESS = 'platform.register_tenant'
const START_PATH = `/start/${PROCESS}`
const OLD_PATH = '/admin/onboarding/new'
const ENTRY_LABEL = 'Register tenant'
/** The fields of the start form (definition_v4.ex @fields). */
const FIELDS = ['slug', 'name', 'hostname', 'realm_id', 'admin_email', 'tenant_type', 'language']

interface Started {
  instanceId: string
  authorization: string
}

/** Every instance a test of this file started: cancelled afterwards when the test did not get that far. */
let started: Started[] = []

const instanceUrl = (id: string) => new URL(`/api/v1/instances/${encodeURIComponent(id)}`, base).toString()

async function instanceStatus(request: APIRequestContext, s: Started): Promise<string> {
  const res = await request.get(instanceUrl(s.instanceId), { headers: { authorization: s.authorization } })
  expect(res.status(), 'read of the started instance').toBe(200)
  return ((await res.json()) as { status: string }).status
}

/** Sign in from the saved state, in English. Answers false when the server's menu has no entry of the process. */
async function openApp(page: Page): Promise<boolean> {
  await page.setViewportSize({ width: 1440, height: 900 })
  await page.addInitScript(() => window.localStorage.setItem('lf-locale', 'en'))
  const menu = page.waitForResponse((r) => new URL(r.url()).pathname === '/api/v1/definitions/startable', {
    timeout: 60_000,
  })
  await page.goto(realm ? `/?realm=${encodeURIComponent(realm)}` : '/')
  const answer = await menu
  expect(answer.status(), 'GET /definitions/startable').toBe(200)
  // The Platform group proves the saved state belongs to the platform tenant: another user must fail, not skip.
  await expect(page.getByTestId('nav-group-platform')).toBeVisible()
  const { items } = (await answer.json()) as { items: { name: string }[] }
  return items.some((e) => e.name === PROCESS)
}

/** Run `act` (which must start the process) and check the first task: open, with its form, never completed. */
async function startAndCancel(page: Page, act: () => Promise<void>): Promise<void> {
  const post = page.waitForResponse(
    (r) => r.request().method() === 'POST' && new URL(r.url()).pathname === '/api/v1/instances',
  )
  await act()
  const response = await post
  expect(response.status(), 'start of the process').toBe(201)
  expect(response.request().postDataJSON()).toMatchObject({ definition_name: PROCESS })
  const instance: Started = {
    instanceId: ((await response.json()) as { instance_id: string }).instance_id,
    authorization: (await response.request().allHeaders())['authorization'],
  }
  started.push(instance)

  await expect(page).toHaveURL(/\/tasks\?task=/)
  const panel = page.getByTestId('task-detail-panel')
  await expect(panel.getByTestId('task-detail-title')).toHaveText('tenant_data')
  await expect(panel.getByTestId('instance-id')).toHaveAttribute('data-instance-id', instance.instanceId)
  for (const field of FIELDS) {
    await expect(panel.getByTestId(`form-field-${field}`)).toBeVisible()
  }
  await expect(page.getByTestId('error-boundary-panel')).toHaveCount(0)

  // T-3303: Cancel on the first task cancels the instance. The task is never completed.
  await panel.getByTestId('task-cancel-button').click()
  const cancelled = page.waitForResponse(
    (r) =>
      r.request().method() === 'POST' &&
      new URL(r.url()).pathname === `/api/v1/instances/${instance.instanceId}/cancel`,
  )
  await page.getByTestId('confirm-dialog-confirm').click()
  expect((await cancelled).ok(), 'cancel of the instance').toBe(true)
  await expect(page.getByTestId('confirm-dialog')).toHaveCount(0)
  await expect(panel.getByTestId('task-cancel-button')).toHaveCount(0)
  await expect.poll(() => instanceStatus(page.request, instance)).toBe('CANCELLED')
  await expect(page.getByTestId('error-boundary-panel')).toHaveCount(0)
}

test.describe('BP-PLATFORM-01 A6: the Start entry of platform.register_tenant on QA', () => {
  test.skip(!state, 'QA_STORAGE_STATE is not set')
  test.use({ storageState: state, baseURL: base })
  // The sign-in round trip of a real build takes longer than the default 30 s.
  test.describe.configure({ timeout: 120_000 })

  test.beforeEach(() => {
    started = []
  })

  // Safety net: a test that failed half way leaves no pending registration on QA.
  test.afterEach(async ({ request }) => {
    for (const s of started) {
      if ((await instanceStatus(request, s)) === 'CANCELLED') continue
      const res = await request.post(`${instanceUrl(s.instanceId)}/cancel`, {
        headers: { authorization: s.authorization },
        data: {},
      })
      expect(res.ok(), `cleanup: cancel instance ${s.instanceId}`).toBe(true)
    }
  })

  test('the side menu entry opens the start form task, Cancel ends the instance', async ({ page }) => {
    const seeded = await openApp(page)
    test.skip(!seeded, 'the menu carries no Start entry of platform.register_tenant (the v4 seed is off)')

    const menu = page.getByTestId('nav-group-platform')
    const entry = menu.getByRole('link', { name: ENTRY_LABEL, exact: true })
    await expect(entry).toHaveAttribute('href', START_PATH)
    // The server-driven entry replaces the static nav item.
    await expect(page.getByTestId('sidenav').locator(`a[href="${OLD_PATH}"]`)).toHaveCount(0)
    await expect(page.getByTestId('error-boundary-panel')).toHaveCount(0)

    await startAndCancel(page, () => entry.click())
  })

  test('the old address redirects to the Start entry, which opens the same task', async ({ page }) => {
    const seeded = await openApp(page)
    test.skip(!seeded, 'the menu carries no Start entry of platform.register_tenant (the v4 seed is off)')
    await expect(page.getByTestId('sidenav').locator(`a[href="${START_PATH}"]`)).toBeVisible()

    const visited: string[] = []
    page.on('framenavigated', (frame) => {
      if (frame === page.mainFrame()) visited.push(new URL(frame.url()).pathname)
    })
    // Inside the app (no reload): the token stays in memory and the menu is already read.
    await startAndCancel(page, () =>
      page.evaluate((path) => {
        window.history.pushState({}, '', path)
        window.dispatchEvent(new PopStateEvent('popstate'))
      }, OLD_PATH),
    )
    expect(visited).toContain(START_PATH)
  })
})
