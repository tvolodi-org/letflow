/** T-4272 (pilot, BP-PLATFORM-01 steps W1/W2 in the browser): on a real build (QA) a signed-in platform administrator
 *  opens the Register tenant task, fills EVERY field of the start form, tenant type and language included, submits it
 *  and gets either success or a READABLE refusal. The old step A6 only looked at the form and cancelled it, so the
 *  path the owner hit (a 500 shown as "The action failed. Try again.", problem reports SR-9 and SR-10) was never run.
 *
 *  T-4326: every variant records its outcome (annotation 'outcome' and a console line); a 200 waits up to 120 s for
 *  the provisioning (instance COMPLETED) and FAILS when it does not end; the empty-hostname variant asserts the derived
 *  hostname and the 'meant to succeed' variant fails on any 4xx.
 *
 *  The spec passes when the server answers 200 (the tenant is made and then deactivated and purged again) or a
 *  closed 4xx refusal whose toast is a sentence of the platform, never the generic "The action failed". A 500 FAILS
 *  it: that is the defect, KNOWN RED until T-4268 (readable refusal) and T-4271 (logged cause) land. Do not loosen it.
 *
 *  Needs a saved browser state (the identity provider's session of a platform administrator):
 *
 *    QA_STORAGE_STATE=/abs/path/state.json E2E_NO_WEBSERVER=1 \
 *      npx playwright test tests/e2e/pilot-register-tenant-full-form-qa.e2e.spec.ts --config=playwright.config.ts
 *
 *  QA_BASE_URL (default https://qa.bizdala.com), QA_REALM as in pilot-register-tenant-start-qa.e2e.spec.ts.
 *  Without QA_STORAGE_STATE the spec is skipped. NO CI JOB RUNS THIS SPEC (the stock e2e job runs a fixed list of
 *  specs); the part that runs in CI is the vitest web/src/pages/tasks/__tests__/TaskDetail.registerPayload.test.tsx,
 *  which pins the exact payload the form builds. No credential is in this file or in the repository.
 */
import { expect, test, type Page, type Response } from '@playwright/test'

const state = process.env.QA_STORAGE_STATE
const base = process.env.QA_BASE_URL || 'https://qa.bizdala.com'
const realm = process.env.QA_REALM

const PROCESS = 'platform.register_tenant'
const ENTRY_LABEL = 'Register tenant'
const GENERIC = /The action failed/i

interface Variant {
  name: string
  tenantType: string
  language: string
  /** 'typed': the form's hostname is slug + the QA suffix; 'empty': the field is left empty (T-4283, derived). */
  hostname: 'typed' | 'empty'
  /** 'any': a 2xx or a readable 4xx passes; 'success': only a 200 with provisioning done passes. */
  expected: 'any' | 'success'
  /** T-4347: 'gmail' = admin on gmail.com and the spec does NOT open the mail destination first (T-4343 must cope). */
  adminDomain?: 'internal' | 'gmail'
}
const SUFFIX = 'letflow.qa.bizdala.com'
// T-4344: the purge route refuses a production tenant (409), so exactly ONE variant is production (the one meant to
// succeed); every other variant is type test and is purged again.
// T-4352: the production variant leaves one unpurgeable tenant and one realm per run, so it runs only on request.
const PRODUCTION_ON = process.env.UAT_E2E_PRODUCTION === '1'
const VARIANTS: Variant[] = [
  { name: 'test, language ru', tenantType: 'test', language: 'ru', hostname: 'typed', expected: 'any' },
  { name: 'empty hostname, derived (T-4283)', tenantType: 'test', language: 'en', hostname: 'empty', expected: 'success' },
  { name: 'meant to succeed, explicit hostname', tenantType: 'production', language: 'en', hostname: 'typed', expected: 'success' },
  // T-4347: type test (purgeable); the domain's destination is deliberately NOT opened before the submit.
  { name: 'admin on gmail.com, destination not opened (T-4347)', tenantType: 'test', language: 'en', hostname: 'typed', expected: 'success', adminDomain: 'gmail' },
]

/** One sentence per variant: an annotation of the report AND a console line (T-4326). */
function recordOutcome(sentence: string): void {
  test.info().annotations.push({ type: 'outcome', description: sentence })
  console.log(`[outcome] ${test.info().title}: ${sentence}`)
}

/** The part of GET /api/v1/instances/:id the spec reads; `error_detail` names the failed step of an ERROR instance. */
interface InstanceRead {
  status?: string
  variables?: Record<string, unknown>
  error_detail?: unknown
}

/** The error of an instance as one short line (the failed function and its kind; no variables, so no secret). */
function describeError(detail: unknown): string {
  if (detail === null || detail === undefined) return 'no error_detail'
  const text = typeof detail === 'string' ? detail : JSON.stringify(detail)
  return text.slice(0, 400)
}

const created: { slug: string; authorization: string; tenantType: string }[] = []
const instances: { id: string; authorization: string }[] = []
/** T-4339: the mail destinations THIS run opened (never one that was already there). */
const doors: { domain: string; authorization: string }[] = []

async function startForm(page: Page): Promise<{ instanceId: string; authorization: string }> {
  await page.setViewportSize({ width: 1440, height: 900 })
  await page.addInitScript(() => window.localStorage.setItem('lf-locale', 'en'))
  const menu = page.waitForResponse((r) => new URL(r.url()).pathname === '/api/v1/definitions/startable', { timeout: 60_000 })
  await page.goto(realm ? `/?realm=${encodeURIComponent(realm)}` : '/')
  const answer = await menu
  expect(answer.status(), 'GET /definitions/startable').toBe(200)
  await expect(page.getByTestId('nav-group-platform')).toBeVisible()
  const { items } = (await answer.json()) as { items: { name: string }[] }
  test.skip(!items.some((e) => e.name === PROCESS), 'the menu carries no Start entry of platform.register_tenant')

  const post = page.waitForResponse((r) => r.request().method() === 'POST' && new URL(r.url()).pathname === '/api/v1/instances')
  await page.getByTestId('nav-group-platform').getByRole('link', { name: ENTRY_LABEL, exact: true }).click()
  const response = await post
  expect(response.status(), 'start of the process').toBe(201)
  const out = {
    instanceId: ((await response.json()) as { instance_id: string }).instance_id,
    authorization: (await response.request().allHeaders())['authorization'],
  }
  instances.push({ id: out.instanceId, authorization: out.authorization })
  await expect(page).toHaveURL(/\/tasks\?task=/)
  await expect(page.getByTestId('task-detail-panel').getByTestId('form-field-slug')).toBeVisible()
  return out
}

test.describe('BP-PLATFORM-01 W: the FULL tenant registration form on QA', () => {
  test.skip(!state, 'QA_STORAGE_STATE is not set')
  test.use({ storageState: state, baseURL: base })
  test.describe.configure({ timeout: 180_000 })

  test.beforeEach(() => {
    created.length = 0
    instances.length = 0
    doors.length = 0
  })

  // A registration the test made is deactivated and purged again; a form left open is cancelled.
  test.afterEach(async ({ request }) => {
    const purgeFailures: string[] = []
    for (const t of created) {
      const headers = { authorization: t.authorization }
      const deactivate = await request.post(new URL(`/api/v1/tenants/${t.slug}/deactivate`, base).toString(), { headers, data: {} })
      const purge = await request.post(new URL(`/api/v1/tenants/${t.slug}/purge`, base).toString(), { headers, data: {} })
      // T-4330: the answers are the only trace of a tenant that stays behind (a purge 409 on QA was never read).
      const purgeBody = purge.ok() ? '' : ` ${(await purge.text()).slice(0, 200)}`
      // T-4344: Letflow.TenantPurge refuses a production tenant outright (409 not_eligible), so the one production
      // variant stays behind, deactivated; a purge that fails on a type-test tenant is a FAILURE of the variant.
      const left = !purge.ok() && t.tenantType === 'production'
      const outcome = purge.ok() ? `purge ${purge.status()}` : left ? `purge ${purge.status()}: not purgeable (production)` : `purge ${purge.status()}: NOT PURGED, a test tenant must be purgeable${purgeBody}`
      const sentence = `cleanup of ${t.slug} (${t.tenantType}): deactivate ${deactivate.status()}, ${outcome}`
      if (t.tenantType === 'production') {
        test.info().annotations.push({ type: 'outcome', description: `one production tenant remains on QA: ${t.slug}` })
      }
      if (!purge.ok() && !left) purgeFailures.push(sentence)
      test.info().annotations.push({ type: 'outcome', description: sentence })
      console.log(`[cleanup] ${sentence}`)
      test.info().annotations.push({ type: 'cleanup', description: sentence })
    }
    // T-4339: close the door this run opened, and only that one (the pinned scenario's own entry stays).
    for (const d of doors) {
      const del = await request.delete(
        new URL(`/api/v1/outbound-destinations?channel=email&destination=${encodeURIComponent(d.domain)}`, base).toString(),
        { headers: { authorization: d.authorization } },
      )
      const sentence = `cleanup of the mail destination ${d.domain}: delete ${del.status()}`
      console.log(`[cleanup] ${sentence}`)
      test.info().annotations.push({ type: 'cleanup', description: sentence })
    }
    for (const i of instances) {
      await request.post(new URL(`/api/v1/instances/${encodeURIComponent(i.id)}/cancel`, base).toString(), {
        headers: { authorization: i.authorization },
        data: {},
      })
    }
    expect(purgeFailures, 'a type-test tenant the purge refused (retention or a state the route refuses)').toEqual([])
  })

  for (const v of VARIANTS) {
    test(`every field filled (${v.name}): success or a readable refusal, never "The action failed"`, async ({ page, request }) => {
      test.skip(v.tenantType === 'production' && !PRODUCTION_ON, 'production variant: only with UAT_E2E_PRODUCTION=1, it leaves one unpurgeable tenant')
      const { instanceId, authorization } = await startForm(page)
      const panel = page.getByTestId('task-detail-panel')
      const id = `${Date.now().toString(36)}${Math.floor(Math.random() * 1e4).toString(36)}`
      const slug = `uat-tmp-e2e-${id}`
      const values: Record<string, string> = {
        slug,
        name: `UAT e2e registration ${id}`,
        hostname: v.hostname === 'empty' ? '' : `${slug}.${SUFFIX}`,
        realm_id: '',
        admin_email: v.adminDomain === 'gmail' ? `uat-tmp-${id}@gmail.com` : `reg-${id}@uat.letflow.internal`,
        tenant_type: v.tenantType,
        language: v.language,
      }
      for (const [field, value] of Object.entries(values)) {
        const input = panel.getByTestId(`form-field-${field}`)
        await input.fill(value)
        await expect(input).toHaveValue(value)
      }

      // T-4339: the notice is sent through the dispatcher, which re-reads the platform tenant's closed outbound
      // allow-list; open the mail destination of this registration's recipient domain before the form is submitted.
      const domain = values.admin_email.split('@')[1]
      const listUrl = new URL('/api/v1/outbound-destinations', base).toString()
      const listed = await request.get(listUrl, { headers: { authorization } })
      const listedText = listed.ok() ? await listed.text() : ''
      const already = listedText.includes(domain)
      // T-4352: how often the list holds the domain (is the add route idempotent?); a count of the text hits.
      const domainCount = listedText.split(domain).length - 1
      test.info().annotations.push({ type: 'outcome', description: `mail destination ${domain}: listed ${domainCount} time(s) before this run's step` })
      if (v.adminDomain === 'gmail') {
        recordOutcome(`mail destination ${domain} NOT opened by this spec (T-4347); already present before: ${already}`)
      } else if (already) {
        recordOutcome(`mail destination ${domain}: already present (not added by this run, left alone)`)
      } else {
        const door = await request.post(listUrl, { headers: { authorization }, data: { channel: 'email', destination: domain } })
        // T-4344: idempotent: 200, 201 and 409 (an entry that exists) are all accepted; only a 201/200 is ours to close.
        if (door.status() === 200 || door.status() === 201) doors.push({ domain, authorization })
        recordOutcome(`mail destination ${domain}: added (POST ${door.status()})`)
        const again = await request.get(listUrl, { headers: { authorization } })
        const afterCount = again.ok() ? (await again.text()).split(domain).length - 1 : -1
        test.info().annotations.push({ type: 'outcome', description: `mail destination ${domain}: listed ${afterCount} time(s) after the add (more than 1 = the route is not idempotent)` })
        expect([200, 201, 409], `POST /outbound-destinations for ${domain}`).toContain(door.status())
      }

      const complete = page.waitForResponse(
        (r: Response) => r.request().method() === 'POST' && /\/api\/v1\/tasks\/[^/]+\/complete$/.test(new URL(r.url()).pathname),
      )
      await panel.getByTestId('task-complete-button').click()
      const response = await complete
      // An empty field is never typed into, so the form leaves its key out of output_variables
      // (TaskDetail only sets a key on a change event); the payload is the filled fields only.
      const sent = Object.fromEntries(Object.entries(values).filter(([, value]) => value !== ''))
      expect(response.request().postDataJSON()).toEqual({ output_variables: sent })

      const status = response.status()
      const toast = page.getByTestId('toast-item').first()
      await expect(toast).toBeVisible()
      const text = (await toast.innerText()).trim()
      if (status >= 500) {
        recordOutcome(`${status} refused: "${text.slice(0, 200)}"`)
      }
      expect(status, 'a 500 is the defect of SR-9 / SR-10 (T-4268, T-4271)').toBeLessThan(500)
      if (status < 300) {
        created.push({ slug, authorization, tenantType: v.tenantType })
        const get = async () => {
          const r = await request.get(new URL(`/api/v1/instances/${encodeURIComponent(instanceId)}`, base).toString(), {
            headers: { authorization },
          })
          return r.ok() ? ((await r.json()) as InstanceRead) : {}
        }
        let last = 'unknown'
        let doneState: InstanceRead = {}
        const deadline = Date.now() + 120_000
        while (Date.now() < deadline) {
          doneState = await get()
          last = doneState.status ?? 'unknown'
          if (last === 'COMPLETED' || last === 'ERROR' || last === 'CANCELLED') break
          await new Promise((resolve) => setTimeout(resolve, 2_000))
        }
        const provisioning = last === 'COMPLETED' ? 'done' : `not done in 120 s (last state ${last})`
        const host = typeof doneState.variables?.hostname === 'string' ? doneState.variables.hostname : ''
        const failure = last === 'ERROR' ? `; error_detail ${describeError(doneState.error_detail)}` : ''
        recordOutcome(`${status} created tenant ${slug}; provisioning ${provisioning}; hostname ${host || '(none)'}${failure}`)
        // The provisioner's demo cap refused the realm: an environment fact of QA (infra's cap), not a defect of
        // the tenant or the form. Say CAP REACHED and skip; every other ERROR stays a red (T-4357).
        if (last === 'ERROR' && /platform_call_realm_create_demo_cap/.test(describeError(doneState.error_detail))) {
          recordOutcome(`CAP REACHED: the provisioner refused the realm of ${slug} (demo realm limit); not a red of the tenant`)
          test.skip(true, 'CAP REACHED: the QA demo realm limit is used up (infra reaps the old realms)')
        }
        expect(last, `provisioning of ${slug} after a ${status}`).toBe('COMPLETED')
        if (v.adminDomain === 'gmail') {
          // Report which way T-4343 went: a notice warning on the instance, and/or a destination created by the platform.
          const tl = await request.get(new URL(`/api/v1/instances/${encodeURIComponent(instanceId)}/timeline`, base).toString(), {
            headers: { authorization },
          })
          const tlText = tl.ok() ? await tl.text() : ''
          const warned = /platform_call_notify_(refused|failed)/.exec(tlText)
          const after = await request.get(listUrl, { headers: { authorization } })
          const nowThere = after.ok() && (await after.text()).includes(domain)
          if (nowThere && !already) doors.push({ domain, authorization })
          recordOutcome(
            `T-4343 way: instance notice warning ${warned ? warned[0] : 'none'}; destination ${domain} exists now: ${nowThere} (before: ${already})`,
          )
        }
        if (v.hostname === 'empty') {
          expect(host, 'the derived hostname (slug + first allowed suffix)').toBe(`${slug}.${SUFFIX}`)
        }
      } else {
        recordOutcome(`${status} refused: "${text.slice(0, 200)}"`)
        // A closed refusal: a sentence the owner can act on, shown to the owner, never the generic text.
        expect(text, 'the refusal text').not.toMatch(GENERIC)
        expect(text.length, 'the refusal text is a sentence').toBeGreaterThan(15)
        expect(v.expected, `a variant meant to succeed was refused with ${status}`).toBe('any')
      }
      await expect(page.getByTestId('error-boundary-panel')).toHaveCount(0)
    })
  }
})
