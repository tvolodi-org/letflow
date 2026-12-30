/** Harness fixtures of the hiring screens (HR slice H3, build row B8; BP-HR-31): the hirings list, the
 *  empty list, the hiring process with the application form of its first step open, a hiring whose
 *  contract step is open, and the states the user meets on the way there: the skeleton of the loading,
 *  the banner of the load error with its retry and the missing permission. Invented people only (D-261).
 *  Own file (one registry line). */
import { useEffect, type ReactElement } from 'react'
import { AuthContext, type AuthContextValue } from '@/auth/AuthContext'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import { RequirePermission } from '@/auth/access'
import HrHiringsPage from '@/modules/hr/HrHiringsPage'
import type { UserSession } from '@/types/api'
import { holdHarnessReady } from '../fixtureFetch'
import { OpenPicker } from './openPicker'
import type { FixtureRoute, HarnessScreen } from '../types'

/** An invented hiring whose first step is open, and one that is closed. */
const OPEN_HIRING = {
  id: 'h-1',
  state: 'open',
  steps: [
    { step: 'application', state: 'open', reason: null },
    { step: 'contract', state: 'pending', reason: null },
    { step: 'hiring_order', state: 'pending', reason: null },
    { step: 'deductions', state: 'pending', reason: null },
    { step: 'personal_sheet', state: 'pending', reason: null },
  ],
  next_step: 'application',
  employee_id: null,
  started_by: 'u-1',
  started_at: '2026-12-15T08:00:00Z',
}
/** The same hiring with the contract step open: the step before it is done. */
const CONTRACT_HIRING = {
  ...OPEN_HIRING,
  id: 'h-2',
  steps: [
    { step: 'application', state: 'done', reason: null },
    { step: 'contract', state: 'open', reason: null },
    { step: 'hiring_order', state: 'pending', reason: null },
    { step: 'deductions', state: 'pending', reason: null },
    { step: 'personal_sheet', state: 'pending', reason: null },
  ],
  next_step: 'contract',
  employee_id: 'c-1',
}
const CLOSED_HIRING = {
  ...OPEN_HIRING,
  id: 'h-3',
  state: 'closed',
  steps: [
    { step: 'application', state: 'done', reason: null },
    { step: 'contract', state: 'not_needed', reason: 'The contract was signed outside the company.' },
    { step: 'hiring_order', state: 'done', reason: null },
    { step: 'deductions', state: 'done', reason: null },
    { step: 'personal_sheet', state: 'done', reason: null },
  ],
  next_step: null,
  employee_id: 'c-1',
}
/** A hiring that will not happen and was cancelled (T-4587): the state is `cancelled` and the audit
 *  entry of the cancel says who cancelled it, when and why. */
const CANCELLED_HIRING = {
  ...OPEN_HIRING,
  id: 'h-5',
  state: 'cancelled',
  steps: [
    { step: 'application', state: 'done', reason: null },
    { step: 'contract', state: 'pending', reason: null },
    { step: 'hiring_order', state: 'pending', reason: null },
    { step: 'deductions', state: 'pending', reason: null },
    { step: 'personal_sheet', state: 'pending', reason: null },
  ],
  next_step: null,
  employee_id: 'c-1',
  cancellation: { by: 'u-1', by_name: 'Aizada S.', at: '2026-12-15T09:30:00Z', reason: 'The candidate withdrew.' },
}
/** A hiring whose fourth step (the statement of the tax deductions) is open: the panel of the hiring shows
 *  the form of the statement (HR slice H3, build row B9; BP-HR-33). */
const DEDUCTIONS_HIRING = {
  ...OPEN_HIRING,
  id: 'h-4',
  steps: [
    { step: 'application', state: 'done', reason: null },
    { step: 'contract', state: 'done', reason: null },
    { step: 'hiring_order', state: 'done', reason: null },
    { step: 'deductions', state: 'open', reason: null },
    { step: 'personal_sheet', state: 'pending', reason: null },
  ],
  next_step: 'deductions',
  employee_id: 'c-1',
  contract_id: 'k-1',
}
/** A hiring whose fifth step (the personal sheet of the candidate) is open: the panel of the hiring shows
 *  the personal sheet of the card (REQ-953, BP-HR-31). */
const SHEET_HIRING = {
  ...OPEN_HIRING,
  id: 'h-6',
  steps: [
    { step: 'application', state: 'done', reason: null },
    { step: 'contract', state: 'done', reason: null },
    { step: 'hiring_order', state: 'done', reason: null },
    { step: 'deductions', state: 'done', reason: null },
    { step: 'personal_sheet', state: 'open', reason: null },
  ],
  next_step: 'personal_sheet',
  employee_id: 'c-1',
  contract_id: 'k-1',
}
/** The card of the candidate: the personal sheet is the card (REQ-953), so the form of the step opens with
 *  the values the card carries. Invented people only (D-261). */
const SHEET_CARD = {
  record_id: 'c-1',
  surname: 'Aibyn',
  name: 'Aliya',
  patronymic: 'Serikovna',
  gender: 'female',
  status: 'candidate',
  birth_date: '1990-04-12',
  birth_place: 'Atyrau',
  citizenship: 'KZ',
  id_doc_kind: 'passport',
  id_doc_number: 'AB1234567',
  id_doc_issuer: 'mia',
  id_doc_issue_date: '2015-04-12',
  iin: '900101123456',
  registration_address: 'Atyrau, Lenin street 1',
  residence_address: 'Atyrau, Lenin street 1',
  family_data: 'Married, one child',
  education: 'higher',
  pensioner: false,
  disability: false,
}
const HIRINGS = [OPEN_HIRING, CLOSED_HIRING, CANCELLED_HIRING]

/** The invented org units and positions the application form offers. */
const UNIT = { record_id: 'u-1', field_values: { code: 'HR', name: 'Human resources', active: true } }
const POSITION = { record_id: 'p-1', field_values: { code: 'HR-SPEC', name: 'HR specialist', org_unit_id: 'u-1', active: true } }

const AUTH = {
  session: { token: 'harness', tenant_id: 'harness-tenant' } as unknown as UserSession,
  isAuthenticated: true,
} as unknown as AuthContextValue
const ACCESS = {
  status: 'ready' as const,
  info: { roles: [], platform_tenant: false, permissions: ['HrAccess'] },
}

/** The approval of the contract (P-13): the number the server takes from the series. */
const approveRoute: FixtureRoute = {
  match: (path, method) => path.endsWith('/approve') && method === 'POST',
  reply: () => ({ status: 200, body: { record_id: 'k-1', number: 'TD-0001', state: 'approved' } }),
}

const listRoute = (items: unknown[], truncated = false): FixtureRoute => ({
  match: (path, method) => path === '/api/v1/modules/hr/hirings' && method === 'GET',
  reply: () => ({ status: 200, body: { items, truncated } }),
})
/** One hiring by its id: the screen reads the hiring of the route it shows. */
const hiringRoute: FixtureRoute = {
  match: (path, method) => path.startsWith('/api/v1/modules/hr/hirings/') && method === 'GET',
  reply: (_state, path) => ({
    status: 200,
    body:
      [OPEN_HIRING, CONTRACT_HIRING, CLOSED_HIRING, DEDUCTIONS_HIRING, CANCELLED_HIRING, SHEET_HIRING].find(
        (h) => path.endsWith(h.id),
      ) ?? OPEN_HIRING,
  }),
}
/** The list of the hirings that the server never answers: the screen shows the skeleton of the loading. */
const pendingListRoute: FixtureRoute = {
  match: (path, method) => path === '/api/v1/modules/hr/hirings' && method === 'GET',
  pending: true,
  reply: () => ({ status: 200, body: { items: [], truncated: false } }),
}
/** The list of the hirings that the server refuses: 500 is the banner with the retry, 403 the missing
 *  permission. It stands before the list of the hirings, so it answers first. */
const failingListRoute = (status: number): FixtureRoute => ({
  match: (path, method) => path === '/api/v1/modules/hr/hirings' && method === 'GET',
  reply: () => ({ status, body: { title: 'Fixture refusal', status, detail: 'employees_invalid' } }),
})
/** The hiring that the server never answers: the panel shows the banner of the load error with its retry. */
const failingHiringRoute: FixtureRoute = {
  match: (path, method) => path.startsWith('/api/v1/modules/hr/hirings/') && method === 'GET',
  reply: () => ({ status: 500, body: { title: 'Fixture refusal', status: 500, detail: 'employees_invalid' } }),
}
/** The org units and positions of the company: the application form offers them. */
const entitiesRoute: FixtureRoute = {
  match: (path, method) => path === '/api/v1/entities/query' && method === 'POST',
  reply: (_state, _path, body) => {
    const type = (body as { entity_type?: string } | undefined)?.entity_type
    return { status: 200, body: { items: type === 'org_unit' ? [UNIT] : [POSITION], next_cursor: null } }
  },
}
/** The units and the positions that the server refuses: the contract form says so and offers a retry. */
const failingEntitiesRoute: FixtureRoute = {
  match: (path, method) => path === '/api/v1/entities/query' && method === 'POST',
  reply: () => ({ status: 403, body: { title: 'Fixture refusal', status: 403, detail: 'forbidden' } }),
}
/** The stored card of the candidate: step 4 opens with the statement the card carries. */
const cardRoute: FixtureRoute = {
  match: (path, method) => path === '/api/v1/modules/hr/employees/c-1' && method === 'GET',
  reply: () => ({ status: 200, body: { record_id: 'c-1' } }),
}
/** The card of the candidate of the personal sheet (REQ-953): the sheet IS the card, so the form of step 5
 *  opens with the values the card carries. */
const sheetCardRoute: FixtureRoute = {
  match: (path, method) => path === '/api/v1/modules/hr/employees/c-1' && method === 'GET',
  reply: () => ({ status: 200, body: SHEET_CARD }),
}
/** The write of the sheet refused by the server: a value the server refuses (a date that is not a date).
 *  The refusal names the field it refused, so the form stands it under that field (the rule 3 of the
 *  design system: a write error stands next to the field the officer wrote in). */
const sheetWriteRefusedRoute: FixtureRoute = {
  match: (path, method) => path === '/api/v1/modules/hr/employees/c-1' && method === 'PATCH',
  reply: () => ({
    status: 422,
    body: {
      type: 'about:blank',
      title: 'Request refused',
      status: 422,
      detail: 'request refused',
      reason: 'field_invalid',
      field: 'birth_place',
    },
  }),
}
/** The four platform dictionaries the card uses (T-5085): the picker of a field of the sheet asks for the
 *  list of the dictionary and for the name of the code the card carries. Invented values (D-261). */
const dictionaryRoute: FixtureRoute = {
  match: (path, method) => path.startsWith('/api/v1/dictionaries/') && method === 'GET',
  reply: (_state, path) => {
    const parts = path.split('/')
    const code = parts[5]
    const names = DICTIONARY_NAMES[code ?? ''] ?? { en: code ?? '', ru: code ?? '', kk: code ?? '' }
    const item = code
      ? { dictionary: parts[4] ?? '', code, names, origin: 'system', active: true, sort: 10, version: 1 }
      : null
    return { status: 200, body: item ? item : { items: [] } }
  },
}
/** The names of the codes of the four dictionaries the sheet shows: the card stores the code, the picker
 *  shows the name of the code in the language of the screen. */
const DICTIONARY_NAMES: Record<string, { en: string; ru: string; kk: string }> = {
  KZ: { en: 'Kazakhstan', ru: 'Казахстан', kk: 'Қазақстан' },
  passport: { en: 'Passport of a citizen', ru: 'Удостоверение личности', kk: 'Азаматтан беру құжаты' },
  mia: {
    en: 'Ministry of Internal Affairs',
    ru: 'Министерство внутренних дел',
    kk: 'Ішкі мәселелер министрлігі',
  },
  higher: { en: 'Higher', ru: 'Высшее', kk: 'Жоғары' },
}
/** The card of the candidate the application form creates. */
const candidateRoute: FixtureRoute = {
  match: (path, method) => path === '/api/v1/modules/hr/employees' && method === 'POST',
  reply: () => ({
    status: 201,
    body: {
      record_id: 'c-9',
      surname: 'Aibyn',
      name: 'Aliya',
      patronymic: 'Serikovna',
      gender: 'female',
      status: 'candidate',
      personnel_number: 'HR-0007',
      warnings: [],
    },
  }),
}

const page = (children: ReactElement): ReactElement => (
  <AuthContext.Provider value={AUTH}>
    <AccessStateProvider state={ACCESS}>
      <div className="lf-main">
        <main className="lf-content">
          <RequirePermission permission="HrAccess">{children}</RequirePermission>
        </main>
      </div>
    </AccessStateProvider>
  </AuthContext.Provider>
)

/** Harness only: clicks the elements with these test ids once each exists, in order (a shot cannot click).
 *  The section of the reason of a step marked not needed opens on a click of "Mark not needed". */
function ClickTestIds({ ids, children }: { ids: string[]; children: ReactElement }): ReactElement {
  useEffect(() => {
    let next = 0
    const t = window.setInterval(() => {
      const el = document.querySelector<HTMLElement>(`[data-testid="${ids[next]}"]`)
      if (el) {
        el.click()
        next += 1
        if (next >= ids.length) window.clearInterval(t)
      }
    }, 30)
    return () => window.clearInterval(t)
  // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [])
  return children
}

/** Harness only: writes into the fields with these test ids once each exists, in order (a shot cannot
 *  type). The value is written the way a keyboard writes it: the native setter of the input and an
 *  `input` event, so the controlled field of React takes the value. */
function TypeInTestIds({
  ids,
  values,
  children,
}: {
  ids: string[]
  values: string[]
  children: ReactElement
}): ReactElement {
  useEffect(() => {
    let next = 0
    const setter = Object.getOwnPropertyDescriptor(window.HTMLInputElement.prototype, 'value')?.set
    const t = window.setInterval(() => {
      const el = document.querySelector<HTMLInputElement>(`[data-testid="${ids[next]}"]`)
      if (el) {
        setter?.call(el, values[next])
        el.dispatchEvent(new Event('input', { bubbles: true }))
        next += 1
        if (next >= ids.length) window.clearInterval(t)
      }
    }, 30)
    return () => window.clearInterval(t)
  // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [])
  return children
}

/** Harness only: writes into the fields with these NAMES (the form of the card writes the name of the
 *  field into its input), then clicks the elements with these test ids. A shot can neither type nor click,
 *  and the click must come after the write (the save of the sheet sends what the officer typed), so the
 *  two are done here in one pass: the write, then a few ticks of waiting for the form to take the value,
 *  then the click.
 *
 *  The screen drives itself, so it holds the ready signal until the click has been answered and the
 *  screen has drawn the result (the same rule as `PressTestId` of the employee screens): without the
 *  hold, the shot is taken before the click. */
function TypeInNamesThenClick({
  names,
  values,
  ids,
  children,
}: {
  names: string[]
  values: string[]
  ids: string[]
  children: ReactElement
}): ReactElement {
  useEffect(() => {
    const release = holdHarnessReady()
    let typed = 0
    let waited = 0
    let clicked = 0
    const setter = Object.getOwnPropertyDescriptor(window.HTMLInputElement.prototype, 'value')?.set
    const t = window.setInterval(() => {
      if (typed < names.length) {
        const el = document.querySelector<HTMLInputElement>(`input[name="${names[typed]}"]`)
        if (el) {
          setter?.call(el, values[typed])
          el.dispatchEvent(new Event('input', { bubbles: true }))
          typed += 1
        }
        return
      }
      // The form takes the value a tick later: the click must not come before it.
      if (waited < 4) {
        waited += 1
        return
      }
      const el = document.querySelector<HTMLElement>(`[data-testid="${ids[clicked]}"]`)
      if (el) {
        el.click()
        clicked += 1
        if (clicked >= ids.length) {
          window.clearInterval(t)
          // The refusal of the server is answered and drawn before the shot is taken.
          window.setTimeout(release, 500)
        }
      }
    }, 30)
    return () => {
      window.clearInterval(t)
      release()
    }
  // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [])
  return children
}

/** A unit of a tree with a long name: the parents stand on the second line of the row. */
const CHILD_UNIT = {
  record_id: 'u-2',
  field_values: { code: 'HR-REC', name: 'Recruitment and adaptation of new employees', parent: 'u-1', active: true },
}
const treeEntitiesRoute: FixtureRoute = {
  match: (path, method) => path === '/api/v1/entities/query' && method === 'POST',
  reply: (_state, _path, body) => ({
    status: 200,
    body: {
      items: (body as { entity_type?: string } | undefined)?.entity_type === 'org_unit' ? [UNIT, CHILD_UNIT] : [POSITION],
      next_cursor: null,
    },
  }),
}

export const hrHiringsScreens: HarnessScreen[] = [
  {
    name: 'hr-hirings',
    routes: [listRoute(HIRINGS), hiringRoute, entitiesRoute, candidateRoute],
    render: () => page(<HrHiringsPage />),
  },
  {
    name: 'hr-hirings-empty',
    routes: [listRoute([]), hiringRoute, entitiesRoute, candidateRoute],
    render: () => page(<HrHiringsPage />),
  },
  {
    name: 'hr-hirings-truncated',
    routes: [listRoute(HIRINGS, true), hiringRoute, entitiesRoute, candidateRoute],
    render: () => page(<HrHiringsPage />),
  },
  {
    name: 'hr-hiring',
    routes: [listRoute(HIRINGS), hiringRoute, entitiesRoute, candidateRoute],
    render: () => page(<HrHiringsPage hiringId="h-1" />),
  },
  {
    name: 'hr-hiring-contract-step',
    routes: [listRoute(HIRINGS), hiringRoute, entitiesRoute, candidateRoute],
    render: () => page(<HrHiringsPage hiringId="h-2" />),
  },
  {
    // The contract form sent empty: the refusal of the server stands under the field that is wrong (the
    // rule 3 of the design system: a write error stands next to the field the officer wrote in).
    name: 'hr-hiring-contract-refusal',
    routes: [listRoute(HIRINGS), hiringRoute, entitiesRoute, candidateRoute],
    render: () =>
      page(
        <ClickTestIds ids={['hr-hiring-contract-submit']}>
          <HrHiringsPage hiringId="h-2" />
        </ClickTestIds>,
      ),
  },
  {
    // A probation of six months: the form warns (a warning, never a refusal, design 5).
    name: 'hr-hiring-contract-warning',
    routes: [listRoute(HIRINGS), hiringRoute, entitiesRoute, candidateRoute],
    render: () =>
      page(
        <TypeInTestIds ids={['hr-hiring-contract-probation-months']} values={['6']}>
          <HrHiringsPage hiringId="h-2" />
        </TypeInTestIds>,
      ),
  },
  {
    // The units and the positions cannot be read: the banner with the retry, and the save is disabled.
    name: 'hr-hiring-contract-org-error',
    routes: [listRoute(HIRINGS), hiringRoute, failingEntitiesRoute, candidateRoute],
    render: () => page(<HrHiringsPage hiringId="h-2" />),
  },
  {
    name: 'hr-hiring-closed',
    routes: [listRoute(HIRINGS), hiringRoute, entitiesRoute, candidateRoute],
    render: () => page(<HrHiringsPage hiringId="h-3" />),
  },
  {
    // The fourth step is open: the panel shows the form of the statement of the tax deductions (B9).
    name: 'hr-hiring-deductions-step',
    routes: [listRoute(HIRINGS), hiringRoute, cardRoute, entitiesRoute, candidateRoute],
    render: () => page(<HrHiringsPage hiringId="h-4" />),
  },
  {
    // The fifth step is open: the panel shows the personal sheet of the candidate (REQ-953). The sheet IS
    // the card, so the form opens with the values the card carries.
    name: 'hr-hiring-personal-sheet-step',
    routes: [listRoute(HIRINGS), hiringRoute, sheetCardRoute, dictionaryRoute, entitiesRoute, candidateRoute],
    render: () => page(<HrHiringsPage hiringId="h-6" />),
  },
  {
    // The save of the sheet is refused by the server: the refusal stands under the field that caused it
    // (the rule 3 of the design system: a write error stands next to the field the officer wrote in).
    name: 'hr-hiring-personal-sheet-refusal',
    routes: [
      listRoute(HIRINGS),
      hiringRoute,
      sheetCardRoute,
      dictionaryRoute,
      sheetWriteRefusedRoute,
      entitiesRoute,
      candidateRoute,
    ],
    render: () =>
      page(
        <TypeInNamesThenClick
          names={['birth_place']}
          values={['Atyrau, Saran street 12']}
          ids={['hr-hiring-personal-sheet-save']}
        >
          <HrHiringsPage hiringId="h-6" />
        </TypeInNamesThenClick>,
      ),
  },
  {
    name: 'hr-hiring-not-needed',
    routes: [listRoute(HIRINGS), hiringRoute, entitiesRoute, candidateRoute],
    render: () =>
      page(
        <ClickTestIds ids={['hr-hiring-not-needed']}>
          <HrHiringsPage hiringId="h-1" />
        </ClickTestIds>,
      ),
  },
  {
    // The cancel of a hiring that will not happen (T-4587): the section of the reason opens on a click
    // of "Cancel the hiring". The hiring whose CONTRACT step is open is the one shown: the application
    // form of the first step is long, and it would push the section of the cancel out of the shot.
    name: 'hr-hiring-cancel',
    routes: [listRoute(HIRINGS), hiringRoute, entitiesRoute, candidateRoute],
    render: () =>
      page(
        <ClickTestIds ids={['hr-hiring-cancel']}>
          <HrHiringsPage hiringId="h-2" />
        </ClickTestIds>,
      ),
  },
  {
    // A hiring that was cancelled: the panel says who cancelled it, when and why.
    name: 'hr-hiring-cancelled',
    routes: [listRoute(HIRINGS), hiringRoute, entitiesRoute, candidateRoute],
    render: () => page(<HrHiringsPage hiringId="h-5" />),
  },
  {
    // The contract step is done: the panel offers the approval of the contract (BP-HR-32, P-13).
    name: 'hr-hiring-contract-approve',
    routes: [approveRoute, listRoute(HIRINGS), hiringRoute, entitiesRoute, candidateRoute],
    render: () => page(<HrHiringsPage hiringId="h-4" />),
  },
  {
    name: 'hr-hirings-loading',
    routes: [pendingListRoute, hiringRoute, entitiesRoute, candidateRoute],
    render: () => page(<HrHiringsPage />),
  },
  {
    // The list loads and the ONE hiring does not: the panel shows the banner of the load error with its
    // retry (the rule 3 of the design system: a load error is a banner and a retry).
    name: 'hr-hiring-error',
    routes: [listRoute(HIRINGS), failingHiringRoute, entitiesRoute, candidateRoute],
    render: () => page(<HrHiringsPage hiringId="h-1" />),
  },
  {
    name: 'hr-hirings-error',
    routes: [failingListRoute(500), hiringRoute, entitiesRoute, candidateRoute],
    render: () => page(<HrHiringsPage />),
  },
  {
    name: 'hr-hirings-denied',
    routes: [failingListRoute(403), hiringRoute, entitiesRoute, candidateRoute],
    render: () => page(<HrHiringsPage />),
  },
  {
    // REQ-971: the open list of the unit picker of the application: a unit of a tree carries its parents.
    name: 'hr-picker-hiring-unit',
    routes: [listRoute(HIRINGS), hiringRoute, treeEntitiesRoute, candidateRoute],
    render: () =>
      page(
        <OpenPicker name="hr-hiring-unit">
          <HrHiringsPage hiringId="h-1" />
        </OpenPicker>,
      ),
  },
]
