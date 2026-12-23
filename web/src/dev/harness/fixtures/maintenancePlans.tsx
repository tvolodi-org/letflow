/** Harness fixtures of the plans screen (BP-MAINTENANCE-26, M-7 B): the plan of every equipment class with its
 *  status actions, the same table for a reader without MaintenancePlanManage, the End confirmation dialog (open,
 *  with its danger action), the same dialog after the server refused the end (409 plan_ended), the load error of
 *  the list, the result of a run of the plans (with failed entries and without) and the caps of the plan (the
 *  limits section below the table, for a holder of ModulesManage). Invented data only. Own file (one registry
 *  line). */
import { useEffect, type ReactElement } from 'react'
import { AuthContext, type AuthContextValue } from '@/auth/AuthContext'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import MaintenancePlansPage from '@/modules/maintenance/MaintenancePlansPage'
import type { UserSession } from '@/types/api'
import { holdHarnessReady } from '../fixtureFetch'
import type { FixtureRoute, HarnessScreen } from '../types'

const work = (key: string, name: string, period: number, unit: 'day' | 'month') => ({
  key,
  name,
  period_value: period,
  period_unit: unit,
  checklist: '',
})

const CLASSES = [
  {
    id: 'k-1',
    code: 'VAN',
    name: 'Delivery vans',
    active: true,
    plan_status: 'active',
    plan_resumed_on: '2026-08-03',
    work_types: [
      work('oil', 'Oil and filter change', 90, 'day'),
      work('inspection', 'Annual technical inspection', 12, 'month'),
    ],
    created_at: '2026-06-01T09:00:00Z',
  },
  {
    id: 'k-2',
    code: 'PRESS',
    name: 'Hydraulic presses',
    active: true,
    plan_status: 'paused',
    plan_resumed_on: null,
    work_types: [work('hydraulics', 'Hydraulics check', 30, 'day')],
    created_at: '2026-06-02T09:00:00Z',
  },
  {
    id: 'k-3',
    code: 'COMPR',
    name: 'Compressors',
    active: true,
    plan_status: 'ended',
    plan_resumed_on: null,
    work_types: [work('belt', 'Belt and filter change', 60, 'day')],
    created_at: '2026-06-03T09:00:00Z',
  },
]

const classesRoute: FixtureRoute = {
  match: (path, method) => path.startsWith('/api/v1/modules/maintenance/classes') && method === 'GET',
  // The screen pages the list: the server answers at most 50 classes at a time and names the next page with
  // the cursor of the last code. The harness seam gives a route the path only (no query string), so the
  // fixture cannot read the cursor it is asked for and always answers "there is a next page": the Load more
  // action of the screen shows, which is the state this screen is reviewed in (owner checklist item 15 — a
  // limit is shown, not hidden). The paging itself is proved by the unit test of the screen.
  reply: (state) => ({
    status: 200,
    body: { rows: state === 'empty' ? [] : CLASSES, next_cursor: state === 'empty' ? null : 'COMPR' },
  }),
}

/** The list cannot be read: the screen answers with its load error and a retry. */
const classesErrorRoute: FixtureRoute = {
  match: (path, method) => path.startsWith('/api/v1/modules/maintenance/classes') && method === 'GET',
  reply: () => ({ status: 500, body: { type: 'about:blank', title: 'Server error', status: 500 } }),
}

const planRoute: FixtureRoute = {
  match: (path, method) => path.startsWith('/api/v1/modules/maintenance/classes/') && method === 'PUT',
  reply: () => ({ status: 200, body: CLASSES[0] }),
}

/** The server refuses the end: the plan of the class is already ended (409 plan_ended of the maintenance
 *  router). The dialog stays open and shows the refusal. */
const planRefusedRoute: FixtureRoute = {
  match: (path, method) => path.startsWith('/api/v1/modules/maintenance/classes/') && method === 'PUT',
  reply: () => ({ status: 409, body: { reason: 'plan_ended' } }),
}

/** The summary of a run of the plans (M-7 B): the orders made, the ones that existed already, the ones that
 *  wait for the next run, the periods skipped, the retired cards and the entries that could not be made. */
const RUN_SUMMARY = {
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

/** The same run without a failed entry: every order was made (or existed already). */
const RUN_SUMMARY_CLEAN = { ...RUN_SUMMARY, waiting: 0, skipped_periods: 0, cards_inactive: 0, failed: [], failed_count: 0 }

const runRoute: FixtureRoute = {
  match: (path, method) => path.endsWith('/plans/run') && method === 'POST',
  reply: () => ({ status: 200, body: RUN_SUMMARY }),
}

const runCleanRoute: FixtureRoute = {
  match: (path, method) => path.endsWith('/plans/run') && method === 'POST',
  reply: () => ({ status: 200, body: RUN_SUMMARY_CLEAN }),
}

const AUTH = { session: { token: 'harness', tenant_id: 'harness-tenant' } as unknown as UserSession, isAuthenticated: true } as unknown as AuthContextValue
const access = (permissions: string[]) => ({ status: 'ready' as const, info: { roles: [], platform_tenant: false, permissions } })
const PLANNER = access(['MaintenanceRead', 'MaintenancePlanManage'])
const READER = access(['MaintenanceRead'])
/** The administrator of the modules: the section of the limits is his alone (ModulesManage). */
const MODULES_ADMIN = access(['MaintenanceRead', 'MaintenancePlanManage', 'ModulesManage'])
/** The run of the plans needs BOTH atoms: MaintenancePlanManage and MaintenanceOrderManage. */
const RUNNER = access(['MaintenanceRead', 'MaintenancePlanManage', 'MaintenanceOrderManage'])

const withAuth = (state: typeof PLANNER, driver: ReactElement | null = null): ReactElement => (
  <AuthContext.Provider value={AUTH}>
    <AccessStateProvider state={state}>
      <div className="lf-main">
        <main className="lf-content">
          <MaintenancePlansPage />
          {driver}
        </main>
      </div>
    </AccessStateProvider>
  </AuthContext.Provider>
)

/** Harness only: presses the End action of the first class once the row is drawn, so the capture shows the
 *  confirmation dialog (a shot cannot click). With `confirm` it also presses the confirm button of the dialog,
 *  and the fixture's route answers the write with a refusal, so the capture shows the refusal in the dialog.
 *  The ready signal is held until the screen has done it. */
function EndDialogDriver({ confirm }: { confirm: boolean }) {
  useEffect(() => {
    const release = holdHarnessReady()
    let timer = 0
    let stop = false
    const press = (selector: string): boolean => {
      const el = document.querySelector<HTMLElement>(selector)
      if (!el) return false
      el.click()
      return true
    }
    const open = (): void => {
      if (stop) return
      if (!press('[data-testid="plans-end-k-1"]')) {
        timer = window.setTimeout(open, 50)
        return
      }
      if (!confirm) {
        timer = window.setTimeout(release, 400)
        return
      }
      timer = window.setTimeout(() => {
        if (stop) return
        press('[data-testid="confirm-dialog-confirm"]')
        // The refusal of the server arrives with the write; the dialog keeps it.
        timer = window.setTimeout(release, 800)
      }, 200)
    }
    open()
    return () => {
      stop = true
      window.clearTimeout(timer)
      release()
    }
  }, [confirm])
  return null
}

/** Harness only: presses the Run button of the panel and then the confirm button of the dialog, so the capture
 *  shows the result of the run (a shot cannot click). The ready signal is held until the screen has done it. */
function RunDriver() {
  useEffect(() => {
    const release = holdHarnessReady()
    let timer = 0
    let stop = false
    const press = (selector: string): boolean => {
      const el = document.querySelector<HTMLElement>(selector)
      if (!el) return false
      el.click()
      return true
    }
    const open = (): void => {
      if (stop) return
      if (!press('[data-testid="plans-run"]')) {
        timer = window.setTimeout(open, 50)
        return
      }
      timer = window.setTimeout(() => {
        if (stop) return
        press('[data-testid="confirm-dialog-confirm"]')
        // The answer of the server arrives with the write; the result block is drawn.
        timer = window.setTimeout(release, 800)
      }, 200)
    }
    open()
    return () => {
      stop = true
      window.clearTimeout(timer)
      release()
    }
  }, [])
  return null
}

const base = { initialPath: '/plans', routePattern: '/plans' }

/** The route of the tenant modules that carries the settings map of the module: the caps of the plan and the
 *  combine mode the module writes itself. */
const SETTINGS_PATH = '/api/v1/tenant/modules/maintenance/settings'

/** The stored map of a tenant that set the horizon of the plan. The empty state of the section is the map of a
 *  tenant that set nothing: the screen shows the defaults. */
const settingsRoute: FixtureRoute = {
  match: (path, method) => path === SETTINGS_PATH && method === 'GET',
  reply: (state) => ({
    status: 200,
    body: {
      module_id: 'maintenance',
      settings:
        state === 'empty'
          ? {}
          : { combine_mode: 'absorb', plan_horizon_days: 45, plan_cap_per_class: 20, plan_cap_per_run: 100 },
    },
  }),
}

/** The write of the map: the server replaces the whole map and answers the stored one. */
const settingsPutRoute: FixtureRoute = {
  match: (path, method) => path === SETTINGS_PATH && method === 'PUT',
  reply: (_state, _path, body) => ({ status: 200, body: { settings: body ?? {} } }),
}

export const maintenancePlansScreens: HarnessScreen[] = [
  { name: 'maintenance-plans', ...base, routes: [classesRoute, planRoute], render: () => withAuth(PLANNER) },
  { name: 'maintenance-plans-readonly', ...base, routes: [classesRoute, planRoute], render: () => withAuth(READER) },
  // The caps of the plan (the limits section below the table), for a holder of ModulesManage.
  {
    name: 'maintenance-plans-limits',
    ...base,
    routes: [classesRoute, planRoute, settingsRoute, settingsPutRoute],
    render: () => withAuth(MODULES_ADMIN),
  },
  // The End confirmation dialog, open (the danger action and the copy of the screen).
  {
    name: 'maintenance-plans-end-dialog',
    ...base,
    routes: [classesRoute, planRoute],
    render: () => withAuth(PLANNER, <EndDialogDriver confirm={false} />),
  },
  // The same dialog after the server refused the end (409 plan_ended).
  {
    name: 'maintenance-plans-end-error',
    ...base,
    routes: [classesRoute, planRefusedRoute],
    render: () => withAuth(PLANNER, <EndDialogDriver confirm />),
  },
  // The list cannot be read: the load error of the screen with its retry.
  {
    name: 'maintenance-plans-load-error',
    ...base,
    routes: [classesErrorRoute, planRoute],
    render: () => withAuth(PLANNER),
  },
  // The result of a run of the plans: the counts of the run and the entries that could not be made.
  {
    name: 'maintenance-plans-run-result',
    ...base,
    routes: [classesRoute, planRoute, runRoute],
    render: () => withAuth(RUNNER, <RunDriver />),
  },
  // The same run without a failed entry: every order was made (or existed already).
  {
    name: 'maintenance-plans-run-clean',
    ...base,
    routes: [classesRoute, planRoute, runCleanRoute],
    render: () => withAuth(RUNNER, <RunDriver />),
  },
]
