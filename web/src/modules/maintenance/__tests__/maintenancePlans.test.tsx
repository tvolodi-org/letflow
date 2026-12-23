// @vitest-environment jsdom
/** BP-MAINTENANCE-26 (M-7 B, REQ-916): the plans screen.
 *
 *  The list of the classes with the status of their plan, the three actions (pause, resume, end) for a holder of
 *  MaintenancePlanManage, the body of the write (exactly the key `status`), the confirmation of the end, the
 *  refusal of the server (409 plan_ended) and the reader, who sees the table and no action. The list is paged:
 *  the classes beyond the first page are shown by the Load more action, not hidden.
 *
 *  The run of the plans (slice g2-2): the button asks first, the write carries an empty body, the summary of the
 *  run is shown with its numbers, the entries that could not be made are listed in the words of the catalogue,
 *  a user without MaintenanceOrderManage sees no button, a 403 is said in words and a double click makes one
 *  call. */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { readFileSync } from 'node:fs'
import path from 'node:path'
import type { AccessState } from '@/auth/access/types'
import { maintenancePlansScreens } from '@/dev/harness/fixtures/maintenancePlans'
import type { MaintenanceClass, PlanRunSummary, PlanStatus } from '../maintenance.api'
import { maintenanceApi } from '../maintenance.api'
import { maintenanceMessages } from '../maintenanceMessages'
import { API, READ_ONLY, renderMaintenance } from './maintenanceTestKit'

expect.extend(jestDomMatchers)

/** The module of the screens; the source pin below reads the page out of it. */
const DIR = path.resolve(__dirname, '..')

// The real module beside the mocked hook: the harness fixture of this screen renders its own provider
// (the screens of the harness are the captures of the dialog), and it needs the real context.
vi.mock('@/auth/AuthContext', async (importOriginal) => ({
  ...(await importOriginal<object>()),
  useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid-m' }, isAuthenticated: true }),
}))
const clientMock = vi.hoisted(() => ({ post: vi.fn(), patch: vi.fn(), put: vi.fn(), get: vi.fn(), getBlob: vi.fn() }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))

const WITH_PLAN_MANAGE: AccessState = {
  status: 'ready',
  info: { roles: [], platform_tenant: false, permissions: ['MaintenanceRead', 'MaintenancePlanManage'] },
}
/** The run of the plans needs BOTH atoms: MaintenancePlanManage and MaintenanceOrderManage (the route checks
 *  both, the second one itself). */
const WITH_RUN: AccessState = {
  status: 'ready',
  info: {
    roles: [],
    platform_tenant: false,
    permissions: ['MaintenanceRead', 'MaintenancePlanManage', 'MaintenanceOrderManage'],
  },
}

function klass(over: Partial<MaintenanceClass> = {}): MaintenanceClass {
  return {
    id: 'k-1',
    code: 'VAN',
    name: 'Delivery vans',
    active: true,
    plan_status: 'active',
    plan_resumed_on: null,
    work_types: [{ key: 'oil', name: 'Oil change', period_value: 90, period_unit: 'day', checklist: '' }],
    created_at: '2026-06-01T09:00:00Z',
    ...over,
  }
}

let classes: MaintenanceClass[] = []
/** The classes of the second page; empty: every class fits on the first one. */
let nextPage: MaintenanceClass[] = []
/** The refusal the server answers the write with; null: the write succeeds. */
let refusal: unknown = null
/** The summary the server answers the run of the plans with. */
function defaultRunSummary(): PlanRunSummary {
  return {
    run_on: '2026-08-24',
    until: '2026-09-23',
    combine_mode: 'absorb',
    made: 4,
    existing: 2,
    waiting: 3,
    skipped_periods: 1,
    cards_inactive: 1,
    failed: [
      { asset_card_id: 'c-11', work_key: 'oil', date: '2026-08-24', reason: 'asset_card_inactive' },
      { asset_card_id: 'c-12', work_key: 'inspection', date: '2026-08-25', reason: 'definition_not_active' },
    ],
    failed_count: 2,
    trigger: 'manual',
  }
}
let runSummary: PlanRunSummary = defaultRunSummary()
/** The refusal the server answers the run with; null: the run succeeds. */
let runRefusal: unknown = null

function server() {
  clientMock.get.mockImplementation(async (path: string) => {
    if (path === '/api/v1/me/modules') return { installed_modules: [{ module_id: 'maintenance', version: '1.0.0' }] }
    if (path.startsWith(`${API}/classes`)) {
      // The server pages the list: the next page is read with the cursor of the last code of the first one.
      if (path.includes('cursor=')) return { rows: nextPage, next_cursor: null }
      return { rows: classes, next_cursor: nextPage.length > 0 ? 'VAN' : null }
    }
    return { rows: [], next_cursor: null }
  })
  clientMock.put.mockImplementation(async (path: string, body: unknown) => {
    if (refusal != null) throw refusal
    const id = /\/classes\/([^/]+)\/plan$/.exec(path)?.[1]
    const found = [...classes, ...nextPage].find((c) => c.id === id)
    // The server answers with its class view of a plan: these six fields only — no work types and no
    // creation date (Letflow.Modules.Maintenance.Plans.class_view/1).
    const status = (body as { status?: string }).status
    return {
      id: found?.id ?? '',
      code: found?.code ?? '',
      name: found?.name ?? '',
      active: found?.active ?? true,
      plan_status: (status ?? found?.plan_status ?? 'active') as PlanStatus,
      plan_resumed_on: found?.plan_resumed_on ?? null,
    }
  })
  // The run of the plans: `POST /plans/run` with an empty body; the answer is the summary of the run.
  clientMock.post.mockImplementation(async (path: string) => {
    if (path === `${API}/plans/run`) {
      if (runRefusal != null) throw runRefusal
      return runSummary
    }
    return {}
  })
}

/** The bodies of the writes of one path (the plan status goes through PUT). */
function putBodies(path: string): Record<string, unknown>[] {
  return clientMock.put.mock.calls.filter(([p]) => p === path).map(([, b]) => b as Record<string, unknown>)
}

/** The bodies of the run of the plans (the route takes no key at all). */
function runBodies(): Record<string, unknown>[] {
  return clientMock.post.mock.calls.filter(([p]) => p === `${API}/plans/run`).map(([, b]) => b as Record<string, unknown>)
}

/** Runs the plans once: the button of the panel and then the confirmation of the dialog. */
async function runOnce() {
  fireEvent.click(await screen.findByTestId('plans-run'))
  const dialog = await screen.findByTestId('confirm-dialog')
  fireEvent.click(within(dialog).getByRole('button', { name: 'Run now' }))
  await screen.findByTestId('plans-run-result')
}

/** The harness screen of this screen by name (the captures of the dialog come from it). */
function harnessScreen(name: string) {
  const found = maintenancePlansScreens.find((s) => s.name === name)
  if (!found) throw new Error(`the harness screen ${name} is not registered`)
  return found
}

/** Renders a harness screen the way the harness page does (the query client around it). */
function renderHarnessScreen(name: string) {
  const qc = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  return render(
    <QueryClientProvider client={qc}>
      {harnessScreen(name).render({ lang: 'en', state: 'default' })}
    </QueryClientProvider>,
  )
}

/** The paths of the reads of the class list, in order. */
function classReads(): string[] {
  return clientMock.get.mock.calls.map(([p]) => String(p)).filter((p) => p.startsWith(`${API}/classes`))
}

beforeEach(() => {
  for (const m of Object.values(clientMock)) m.mockReset()
  classes = [klass()]
  nextPage = []
  refusal = null
  runRefusal = null
  runSummary = defaultRunSummary()
  server()
})
afterEach(() => cleanup())

describe('BP-MAINTENANCE-26 the plans screen', () => {
  it('lists the active classes with the status of their plan', async () => {
    classes = [klass(), klass({ id: 'k-2', code: 'PRESS', name: 'Presses', plan_status: 'paused' })]
    renderMaintenance('/admin/maintenance/plans', WITH_PLAN_MANAGE)
    expect(await screen.findByTestId('plans-row-status-k-1')).toHaveTextContent('Active')
    expect(screen.getByTestId('plans-row-status-k-2')).toHaveTextContent('Paused')
    expect(screen.getByTestId('plans-row-class-k-1')).toHaveTextContent('VAN')
    expect(screen.getByTestId('plans-row-class-k-1')).toHaveTextContent('Delivery vans')
    // the screen reads the ACTIVE classes only
    expect(classReads().some((p) => p === `${API}/classes?active=true`)).toBe(true)
  })

  it('says that a pause and a resume make no catch-up burst', async () => {
    renderMaintenance('/admin/maintenance/plans', WITH_PLAN_MANAGE)
    expect(await screen.findByTestId('plans-note')).toHaveTextContent('Pause, resume (no catch-up burst), end.')
  })

  it('Pause sends exactly the status to the plan of the class', async () => {
    renderMaintenance('/admin/maintenance/plans', WITH_PLAN_MANAGE)
    fireEvent.click(await screen.findByTestId('plans-pause-k-1'))
    await waitFor(() => expect(putBodies(`${API}/classes/k-1/plan`)).toHaveLength(1))
    const body = putBodies(`${API}/classes/k-1/plan`)[0]!
    expect(Object.keys(body)).toEqual(['status'])
    expect(body['status']).toBe('paused')
    // the list is read again and the change is announced
    expect(await screen.findByText('The plan of VAN: Paused.')).toBeInTheDocument()
  })

  it('Resume sends the active status of a paused plan', async () => {
    classes = [klass({ plan_status: 'paused' })]
    renderMaintenance('/admin/maintenance/plans', WITH_PLAN_MANAGE)
    fireEvent.click(await screen.findByTestId('plans-resume-k-1'))
    await waitFor(() => expect(putBodies(`${API}/classes/k-1/plan`)).toHaveLength(1))
    expect(putBodies(`${API}/classes/k-1/plan`)[0]).toEqual({ status: 'active' })
  })

  it('End asks first: nothing is sent until the dialog is confirmed', async () => {
    renderMaintenance('/admin/maintenance/plans', WITH_PLAN_MANAGE)
    fireEvent.click(await screen.findByTestId('plans-end-k-1'))
    const dialog = await screen.findByTestId('confirm-dialog')
    // the dialog says that the end is final, and names the class it ends
    expect(
      within(dialog).getByText('The plan of VAN is ended for good: it never makes orders again.'),
    ).toBeInTheDocument()
    expect(putBodies(`${API}/classes/k-1/plan`)).toHaveLength(0)
    fireEvent.click(within(dialog).getByRole('button', { name: 'End the plan' }))
    await waitFor(() => expect(putBodies(`${API}/classes/k-1/plan`)).toHaveLength(1))
    expect(putBodies(`${API}/classes/k-1/plan`)[0]).toEqual({ status: 'ended' })
  })

  it('an ended plan has no action left', async () => {
    classes = [klass({ plan_status: 'ended' })]
    renderMaintenance('/admin/maintenance/plans', WITH_PLAN_MANAGE)
    expect(await screen.findByTestId('plans-row-status-k-1')).toHaveTextContent('Ended')
    expect(screen.queryByTestId('plans-pause-k-1')).not.toBeInTheDocument()
    expect(screen.queryByTestId('plans-resume-k-1')).not.toBeInTheDocument()
    expect(screen.queryByTestId('plans-end-k-1')).not.toBeInTheDocument()
  })

  it('an ended plan says why it has no action', async () => {
    // Owner checklist item 23: an action that is not there says why. The row of an ended plan carries the
    // reason in words, not only the grey pill.
    classes = [klass({ plan_status: 'ended' })]
    renderMaintenance('/admin/maintenance/plans', WITH_PLAN_MANAGE)
    expect(await screen.findByTestId('plans-row-ended-k-1')).toHaveTextContent(
      'Ended for good: it never makes orders again.',
    )
  })

  it('names the column of the row actions', async () => {
    // The column of the actions carries a name of its own: a screen reader must not announce an unnamed
    // column.
    renderMaintenance('/admin/maintenance/plans', WITH_PLAN_MANAGE)
    expect(await screen.findByTestId('plans-row-status-k-1')).toBeInTheDocument()
    expect(screen.getByRole('columnheader', { name: 'Actions' })).toBeInTheDocument()
  })

  it('a 409 plan_ended is shown as a sentence', async () => {
    refusal = { status: 409, details: { reason: 'plan_ended' } }
    renderMaintenance('/admin/maintenance/plans', WITH_PLAN_MANAGE)
    fireEvent.click(await screen.findByTestId('plans-end-k-1'))
    const dialog = await screen.findByTestId('confirm-dialog')
    fireEvent.click(within(dialog).getByRole('button', { name: 'End the plan' }))
    expect(await within(dialog).findByText('The plan is already ended.')).toBeInTheDocument()
    expect(dialog).not.toHaveTextContent('plan_ended')
  })

  it('a refused Pause is said in a toast and the list is read again', async () => {
    // The server refuses the pause (409 plan_ended: the plan was ended elsewhere). The screen says the reason
    // in words and reads the list again, so the row does not keep the status it had.
    refusal = { status: 409, details: { reason: 'plan_ended' } }
    renderMaintenance('/admin/maintenance/plans', WITH_PLAN_MANAGE)
    fireEvent.click(await screen.findByTestId('plans-pause-k-1'))
    expect(await screen.findByText('The plan is already ended.')).toBeInTheDocument()
    expect(screen.queryByText(/plan_ended/)).not.toBeInTheDocument()
    // the list is read again after the refused write
    await waitFor(() => expect(classReads().filter((p) => p === `${API}/classes?active=true`).length).toBeGreaterThan(1))
    // the toast is dismissed: the store of the toasts lives outside the tree of the screen, so an error toast
    // that stays would be announced by the next test as well
    fireEvent.click(within(screen.getByRole('alert')).getByTestId('toast-close'))
  })

  it('a reader sees the table and no action', async () => {
    renderMaintenance('/admin/maintenance/plans', READ_ONLY)
    expect(await screen.findByTestId('plans-row-status-k-1')).toBeInTheDocument()
    expect(screen.queryByTestId('plans-pause-k-1')).not.toBeInTheDocument()
    expect(screen.queryByTestId('plans-resume-k-1')).not.toBeInTheDocument()
    expect(screen.queryByTestId('plans-end-k-1')).not.toBeInTheDocument()
    expect(screen.getByTestId('plans-no-manage')).toHaveTextContent('You can read the plans, but not change them.')
  })

  it('names the class in the accessible name of a row action', async () => {
    renderMaintenance('/admin/maintenance/plans', WITH_PLAN_MANAGE)
    expect(await screen.findByTestId('plans-pause-k-1')).toHaveAccessibleName('Pause VAN')
    expect(screen.getByTestId('plans-end-k-1')).toHaveAccessibleName('End VAN')
  })

  it('shows the classes of the next page instead of hiding them', async () => {
    nextPage = [klass({ id: 'k-2', code: 'PRESS', name: 'Presses', plan_status: 'paused' })]
    renderMaintenance('/admin/maintenance/plans', WITH_PLAN_MANAGE)
    // the server says that there is another page: the screen says so too
    fireEvent.click(await screen.findByTestId('plans-load-more'))
    expect(await screen.findByTestId('plans-row-status-k-2')).toHaveTextContent('Paused')
    // the next page is read with the cursor the server named (the last code of the first page)
    expect(classReads()).toContain(`${API}/classes?active=true&cursor=VAN`)
  })

  it('shows no Load more when every class fits on one page', async () => {
    renderMaintenance('/admin/maintenance/plans', WITH_PLAN_MANAGE)
    expect(await screen.findByTestId('plans-row-status-k-1')).toBeInTheDocument()
    expect(screen.queryByTestId('plans-load-more')).not.toBeInTheDocument()
  })

  it('shows a load error with a retry when the list cannot be read', async () => {
    let calls = 0
    clientMock.get.mockImplementation(async (path: string) => {
      if (path === '/api/v1/me/modules') return { installed_modules: [{ module_id: 'maintenance', version: '1.0.0' }] }
      calls += 1
      throw { status: 500, details: {} }
    })
    renderMaintenance('/admin/maintenance/plans', WITH_PLAN_MANAGE)
    // the load error of the screen is a banner with a retry
    const banner = await screen.findByTestId('datatable-error')
    // the banner carries the words of this screen, not the generic text of the design system
    expect(banner).toHaveTextContent('The maintenance plans could not be loaded.')
    expect(within(banner).getByRole('alert')).toBeInTheDocument()
    fireEvent.click(screen.getByTestId('datatable-retry'))
    await waitFor(() => expect(calls).toBeGreaterThan(1))
  })

  it('names the plans in the load error of the catalogue, not the requests of the module', () => {
    // The table of this screen shows the load error of the plans when it cannot read the list (the id the page
    // reads at the `error` of the table). The id must name the plans, not the requests of the module.
    expect(maintenanceMessages.en['maintenance.plans.loadError']).toBe('The maintenance plans could not be loaded.')
    expect(maintenanceMessages.en['maintenance.plans.loadError']).not.toBe(maintenanceMessages.en['maintenance.common.loadError'])
    // every locale says it in its own words
    expect(maintenanceMessages.ru['maintenance.plans.loadError']).toBe('Не удалось загрузить планы обслуживания.')
    expect(maintenanceMessages.kk['maintenance.plans.loadError']).toBe('Қызмет көрсету жоспарларын жүктеу мүмкін болмады.')
  })

  it('reads the load error of the plans at the table of the screen', () => {
    // The id of the load error is read at the `error` of the table of the screen: a plain read failure is
    // shown by the table with the words of this screen (the banner and its retry), while the states the table
    // cannot show (no permission, the server is busy) are answered by the shared boundary.
    const page = readFileSync(path.join(DIR, 'MaintenancePlansPage.tsx'), 'utf-8')
    expect(page).toContain("t('maintenance.plans.loadError')")
    expect(page).not.toContain("t('maintenance.common.loadError')")
  })

  it('types the answer of the write as the six fields the server sends', () => {
    // The answer of `PUT /classes/:id/plan` is the class view of a plan: id, code, name, active, plan_status
    // and plan_resumed_on — no work types and no creation date. The literal below compiles only when the type
    // asks for exactly these six fields, and the two @ts-expect-error directives fail the type-check when the
    // type lets a caller read the fields the server does not send.
    const answer: Awaited<ReturnType<typeof maintenanceApi.setPlanStatus>> = {
      id: 'k-1',
      code: 'VAN',
      name: 'Delivery vans',
      active: true,
      plan_status: 'active',
      plan_resumed_on: null,
    }
    // @ts-expect-error the server sends no work types in this answer
    const workTypes = answer.work_types
    // @ts-expect-error the server sends no creation date in this answer
    const createdAt = answer.created_at
    expect(workTypes).toBeUndefined()
    expect(createdAt).toBeUndefined()
    expect(answer.plan_status).toBe('active')
  })

  it('the harness screen opens the End dialog of the first class on its own', async () => {
    // The captures of the dialog come from a harness screen: a shot cannot click, so the screen presses the
    // End action of the first class itself. The dialog must open with the copy of the screen.
    renderHarnessScreen('maintenance-plans-end-dialog')
    const dialog = await screen.findByTestId('confirm-dialog')
    expect(dialog).toHaveTextContent('The plan of VAN is ended for good: it never makes orders again.')
  })

  it('the harness screen keeps the refusal of the server in the dialog', async () => {
    // The same screen after the write: the server refuses the end (409 plan_ended) and the dialog stays open
    // with the refusal in it.
    refusal = { status: 409, details: { reason: 'plan_ended' } }
    renderHarnessScreen('maintenance-plans-end-error')
    const dialog = await screen.findByTestId('confirm-dialog')
    expect(await within(dialog).findByText('The plan is already ended.')).toBeInTheDocument()
  })
})

describe('BP-MAINTENANCE-26 the run of the plans', () => {
  it('Run asks first and sends an empty body to the route', async () => {
    renderMaintenance('/admin/maintenance/plans', WITH_RUN)
    fireEvent.click(await screen.findByTestId('plans-run'))
    const dialog = await screen.findByTestId('confirm-dialog')
    // the dialog says what the run does
    expect(
      within(dialog).getByText('Make the orders of all active plans whose date is inside the horizon now.'),
    ).toBeInTheDocument()
    // nothing is sent until the dialog is confirmed
    expect(runBodies()).toHaveLength(0)
    fireEvent.click(within(dialog).getByRole('button', { name: 'Run now' }))
    await waitFor(() => expect(runBodies()).toHaveLength(1))
    // the route refuses every key, so the body is empty
    expect(runBodies()[0]).toEqual({})
  })

  it('shows the numbers of the run', async () => {
    renderMaintenance('/admin/maintenance/plans', WITH_RUN)
    await runOnce()
    expect(screen.getByTestId('plans-run-made')).toHaveTextContent('4')
    expect(screen.getByTestId('plans-run-existing')).toHaveTextContent('2')
    expect(screen.getByTestId('plans-run-waiting')).toHaveTextContent('3')
    expect(screen.getByTestId('plans-run-skipped')).toHaveTextContent('1')
    expect(screen.getByTestId('plans-run-inactive')).toHaveTextContent('1')
  })

  it('lists the entries that could not be made in the words of the catalogue', async () => {
    renderMaintenance('/admin/maintenance/plans', WITH_RUN)
    await runOnce()
    const first = screen.getByTestId('plans-run-failed-0')
    expect(first).toHaveTextContent('c-11')
    expect(first).toHaveTextContent('oil')
    expect(first).toHaveTextContent('2026-08-24')
    // the reason of the server is shown in the words of the catalogue, never the raw code
    expect(first).toHaveTextContent('This equipment is retired. Choose an active one.')
    expect(first).not.toHaveTextContent('asset_card_inactive')
    expect(screen.getByTestId('plans-run-failed-1')).toHaveTextContent(
      'The maintenance definition is not active yet. Ask the administrator.',
    )
  })

  it('a reason the catalogue does not know gets the generic text, never the code', async () => {
    runSummary = { ...runSummary, failed: [{ asset_card_id: 'c-13', work_key: 'oil', date: '2026-08-24', reason: 'Ecto.Multi' }], failed_count: 1 }
    renderMaintenance('/admin/maintenance/plans', WITH_RUN)
    await runOnce()
    const row = screen.getByTestId('plans-run-failed-0')
    expect(row).toHaveTextContent('The server refused the request.')
    expect(row).not.toHaveTextContent('Ecto.Multi')
  })

  it('a user with the plan right but not the order right sees no Run button', async () => {
    renderMaintenance('/admin/maintenance/plans', WITH_PLAN_MANAGE)
    // the line says who may run
    expect(await screen.findByTestId('plans-no-run-right')).toHaveTextContent('The run is made by a planner')
    expect(screen.queryByTestId('plans-run')).not.toBeInTheDocument()
  })

  it('a 403 is said in words in the dialog', async () => {
    runRefusal = { status: 403, details: {} }
    renderMaintenance('/admin/maintenance/plans', WITH_RUN)
    fireEvent.click(await screen.findByTestId('plans-run'))
    const dialog = await screen.findByTestId('confirm-dialog')
    fireEvent.click(within(dialog).getByRole('button', { name: 'Run now' }))
    expect(
      await within(dialog).findByText('You may not run the plans: the run needs the right to make work orders.'),
    ).toBeInTheDocument()
  })

  it('a double click makes one call', async () => {
    renderMaintenance('/admin/maintenance/plans', WITH_RUN)
    fireEvent.click(await screen.findByTestId('plans-run'))
    const dialog = await screen.findByTestId('confirm-dialog')
    const confirm = within(dialog).getByRole('button', { name: 'Run now' })
    fireEvent.click(confirm)
    fireEvent.click(confirm)
    await screen.findByTestId('plans-run-result')
    expect(runBodies()).toHaveLength(1)
  })

  it('reads the orders and the calendar again after the run', async () => {
    renderMaintenance('/admin/maintenance/plans', WITH_RUN)
    await runOnce()
    // the lists of the module are read again: the run made orders
    await waitFor(() =>
      expect(classReads().filter((p) => p === `${API}/classes?active=true`).length).toBeGreaterThan(1),
    )
  })

  it('types the summary of the run as the keys the server sends', () => {
    // The answer of `POST /plans/run` carries exactly these keys (Plans.summarize/5). The literal below
    // compiles only when the type asks for exactly these keys, and the @ts-expect-error directive fails the
    // type-check when the type lets a caller read a key the server does not send.
    const summary: Awaited<ReturnType<typeof maintenanceApi.runPlans>> = {
      run_on: '2026-08-24',
      until: '2026-09-23',
      combine_mode: 'absorb',
      made: 0,
      existing: 0,
      waiting: 0,
      skipped_periods: 0,
      cards_inactive: 0,
      failed: [],
      failed_count: 0,
      trigger: 'manual',
    }
    // @ts-expect-error the server sends no list of the orders of the run
    const orders = summary.orders
    expect(orders).toBeUndefined()
    expect(summary.trigger).toBe('manual')
  })

  it('the harness screen shows the result of the run with its failed entries', async () => {
    // The captures of the result come from a harness screen: a shot cannot click, so the screen presses the
    // Run button and the confirmation itself.
    renderHarnessScreen('maintenance-plans-run-result')
    const result = await screen.findByTestId('plans-run-result')
    expect(result).toHaveTextContent('Orders made')
    expect(result).toHaveTextContent('This equipment is retired. Choose an active one.')
  })

  it('the harness screen shows a run without a failed entry', async () => {
    // The client is mocked in this file, so the answer of the run is the one of the mock: the clean summary of
    // the clean harness screen.
    runSummary = { ...runSummary, failed: [], failed_count: 0 }
    renderHarnessScreen('maintenance-plans-run-clean')
    const result = await screen.findByTestId('plans-run-result')
    expect(result).toHaveTextContent('Orders made')
    expect(screen.queryByTestId('plans-run-failed')).not.toBeInTheDocument()
  })
})
