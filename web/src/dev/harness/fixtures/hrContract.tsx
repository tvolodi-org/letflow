/** Harness fixtures of the tab "Contract" of the employee card (REQ-941 part 4, SR-21, BP-HR-32): the
 *  labour contract form of the card, read and written through the two employee routes of the server
 *  (`GET /employees/:id/contracts` and `POST /employees/:id/contracts`). The empty form of a card that has
 *  no contract, the saved contract with its number and the state of its register row, and the refusal of
 *  the server that stands under the field it names. Invented people only (D-261): no name of a real person
 *  is in this file. Own file (one registry line). */
import { signerChoicesRoute } from './hrSignerChoices'
import { useEffect, type ReactElement } from 'react'
import { OpenPicker } from './openPicker'
import { AuthContext, type AuthContextValue } from '@/auth/AuthContext'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import HrEmployeesPage from '@/modules/hr/HrEmployeesPage'
import type { UserSession } from '@/types/api'
import type { FixtureRoute, HarnessScreen } from '../types'

/** An invented card of the company: a candidate whose contract was never entered. */
const CARD = {
  record_id: 'card-1',
  personnel_number: '000001',
  org_unit_id: 'unit-1',
  position_id: 'pos-1',
  surname: 'Invented',
  name: 'Employee',
  patronymic: 'Testovich',
  gender: 'male',
  status: 'candidate',
  birth_date: '1990-01-15',
  citizenship: 'Inventedland',
  iin: '000000000001',
  registration_address: 'Invented Street 1',
  residence_address: 'Invented Street 1',
  pensioner: false,
  disability: false,
}

const UNIT = { record_id: 'unit-1', field_values: { name: 'Invented Unit', code: 'U-1', active: true } }
const POSITION = {
  record_id: 'pos-1',
  field_values: { name: 'Invented Position', code: 'P-1', org_unit_id: 'unit-1', active: true },
}

/** The contract of a card that has none: an empty contract and no number (the form is empty, not an
 *  error). */
const EMPTY_CONTRACT = {
  employee_id: 'card-1',
  contract: {},
  contract_id: null,
  number: null,
  state: null,
  register_row_id: null,
  assignment: null,
}

/** The terms of a contract that was entered on the card. */
const TERMS = {
  kind: 'fixed_term',
  contract_date: '2026-01-10',
  start_date: '2026-01-15',
  end_date: '2027-01-15',
  unit_id: 'unit-1',
  position_id: 'pos-1',
  work_place: 'Almaty',
  conclusion_place: 'Astana',
  salary: '150000',
  probation_months: 3,
  probation_from: '2026-01-15',
  probation_to: '2026-04-15',
  probation_reason: '',
}

/** A contract that was saved: the terms, the number of its register row, the state of that row and the
 *  assignment row the form opened for the employee. */
const SAVED_CONTRACT = {
  employee_id: 'card-1',
  contract: TERMS,
  contract_id: 'c-1',
  number: 'Д-000012',
  state: 'valid',
  register_row_id: 'r-1',
  assignment: { record_id: 'as-1', unit_id: 'unit-1', position_id: 'pos-1', from_date: '2026-01-15' },
}

/** T-5366: the values the saved row stores for its signer. */
const STORED_SIGNER = { signer_id: 's-1', name: 'Invented Director', title: 'Director', basis: 'charter' }

/** The saved contract as each signer case reads it: the stored director; the chosen deputy; a company
 *  that had no signer; a row posted before the signer was stored (`by-date`). */
function savedContract(signer: 'director' | 'deputy' | 'period' | 'none' | 'by-date') {
  if (signer === 'director') return { ...SAVED_CONTRACT, signer_snapshot: STORED_SIGNER }
  if (signer === 'deputy') return { ...SAVED_CONTRACT, contract: { ...TERMS, signer_id: 's-2' } }
  if (signer === 'period') return { ...SAVED_CONTRACT, contract: { ...TERMS, signer_id: 's-3' } }
  if (signer === 'none') return { ...SAVED_CONTRACT, signer_snapshot: { none: true } }
  return SAVED_CONTRACT
}

/** The refusal of the server, in the shape the server sends it: the problem of the RFC 9457 with the
 *  `reason` in the extensions and the field the refusal names beside it (RouterKit.unprocessable/3 of
 *  the product: `unprocessable(conn, "field_invalid", %{"field" => key})`). The screen reads the field
 *  out of it and stands the refusal under that field. */
const REFUSED_SALARY = {
  type: 'https://letflow/problems/unprocessable-entity',
  title: 'Unprocessable Entity',
  status: 422,
  detail: 'request refused',
  reason: 'field_invalid',
  field: 'salary',
}

const AUTH = {
  session: { token: 'harness', tenant_id: 'harness-tenant' } as unknown as UserSession,
  isAuthenticated: true,
} as unknown as AuthContextValue
const ACCESS = {
  status: 'ready' as const,
  info: { roles: [], platform_tenant: false, permissions: ['HrAccess'] },
}

const page = (element: ReactElement): ReactElement => (
  <AuthContext.Provider value={AUTH}>
    <AccessStateProvider state={ACCESS}>
      <div className="lf-main">
        <main className="lf-content">{element}</main>
      </div>
    </AccessStateProvider>
  </AuthContext.Provider>
)

const employeesRoute: FixtureRoute = {
  match: (path, method) => path.split('?')[0] === '/api/v1/modules/hr/employees' && method === 'GET',
  reply: () => ({ status: 200, body: { items: [CARD], next_cursor: null } }),
}
const cardRoute: FixtureRoute = {
  match: (path, method) => path === '/api/v1/modules/hr/employees/card-1' && method === 'GET',
  reply: () => ({ status: 200, body: CARD }),
}
const orgRoute: FixtureRoute = {
  match: (path, method) => path === '/api/v1/entities/query' && method === 'POST',
  reply: (_state, _path, body) => ({
    status: 200,
    body: {
      items: (body as { entity_type?: string })?.entity_type === 'org_position' ? [POSITION] : [UNIT],
      next_cursor: null,
    },
  }),
}
/** The working calendar of the year: the working time of the company is read from it, never typed. */
const calendarRoute: FixtureRoute = {
  match: (path, method) => path === '/api/v1/modules/hr/working-calendar' && method === 'GET',
  reply: () => ({
    status: 200,
    body: { items: [], year: 2026, source: 'company', schedule: { hours_per_day: 8 }, today: '2026-12-24' },
  }),
}
/** The platform dictionaries the card reads (T-5085): the card shows the NAME of the code, so the
 *  fixture answers the list of the dictionary and, for a code the list holds, the value by its code.
 *  Invented values only (D-261): the country of the invented card and the three lists the card leaves
 *  empty (the card holds no code of them, so it asks for none). */
const DICTIONARY_VALUES: Record<string, unknown[]> = {
  countries: [
    {
      dictionary: 'countries',
      code: 'Inventedland',
      names: { kk: 'Оймақ', ru: 'Изобретлэнд', en: 'Inventedland' },
      origin: 'system',
      active: true,
      sort: 10,
      version: 1,
    },
  ],
}
const dictionariesRoute: FixtureRoute = {
  match: (path, method) => path.startsWith('/api/v1/dictionaries/') && method === 'GET',
  reply: (_state, path) => {
    const parts = path.split('/')
    const dictionary = parts[4] ?? ''
    const code = parts[5]
    const items = DICTIONARY_VALUES[dictionary] ?? []
    if (code) {
      const hit = items.find((i) => (i as { code: string }).code === code)
      return hit
        ? { status: 200, body: hit }
        : { status: 404, body: { type: 'about:blank', title: 'Not Found', status: 404 } }
    }
    return { status: 200, body: { items } }
  },
}

/** The routes of the contract of the card.
 *
 *  `saved` says what the read answers: the empty contract of a card that has none, or the contract that
 *  was saved (with its number and the state of its register row). `refuse` makes the save refuse the
 *  salary with the `field_invalid` of the server, so the refusal stands under the field it names. */
function contractRoutes(
  options: { saved?: boolean; refuse?: boolean; signer?: 'director' | 'deputy' | 'period' | 'none' | 'by-date' } = {},
): FixtureRoute[] {
  const read: FixtureRoute = {
    match: (path, method) => path === '/api/v1/modules/hr/employees/card-1/contracts' && method === 'GET',
    reply: () => ({ status: 200, body: options.saved ? savedContract(options.signer ?? 'director') : EMPTY_CONTRACT }),
  }
  const write: FixtureRoute = {
    match: (path, method) => path === '/api/v1/modules/hr/employees/card-1/contracts' && method === 'POST',
    reply: () =>
      options.refuse
        ? { status: 422, body: REFUSED_SALARY }
        : { status: 201, body: { ...SAVED_CONTRACT, assignment_row_id: 'as-1' } },
  }
  return [
    employeesRoute,
    cardRoute,
    read,
    write,
    orgRoute,
    calendarRoute,
    dictionariesRoute,
    signerChoicesRoute(options.signer === 'by-date' || options.signer === 'period' ? 'director' : options.signer),
  ]
}

/** The routes of the card of a DISMISSED employee: the read-only card (the server refuses the write of a
 *  dismissed card with `card_read_only`, so the form shows the values and no save button) and the
 *  contract that was entered on it before the dismissal. */
function dismissedRoutes(): FixtureRoute[] {
  const dismissed = { ...CARD, status: 'dismissed' }
  return [
    { ...employeesRoute, reply: () => ({ status: 200, body: { items: [dismissed], next_cursor: null } }) },
    { ...cardRoute, reply: () => ({ status: 200, body: dismissed }) },
    ...contractRoutes({ saved: true }).slice(2),
  ]
}

/** The shot tool presses nothing, so the fixture does: the save button of the form. The button appears
 *  when the form is rendered, so the poll repeats until it is there. */
function PressSave(): null {
  useEffect(() => {
    const timer = window.setInterval(() => {
      const button = document.querySelector<HTMLButtonElement>('[data-testid="hr-contract-save"]')
      if (button instanceof HTMLButtonElement && !button.disabled) {
        button.click()
        window.clearInterval(timer)
      }
    }, 100)
    return () => window.clearInterval(timer)
  }, [])
  return null
}

const card = (routes: FixtureRoute[], options: { press?: boolean } = {}): HarnessScreen => ({
  name: 'hr-contract-card',
  initialPath: '/admin/hr/employees/card-1',
  routePattern: '/admin/hr/employees/:id',
  routes,
  render: () => (
    <>
      {page(<HrEmployeesPage employeeId="card-1" initialTab="contract" />)}
      {options.press ? <PressSave /> : null}
    </>
  ),
})

export const hrContractScreens: HarnessScreen[] = [
  {
    // The contract of a card that has none: the empty form of the terms, with the working time of the
    // company and without a number (the number comes with the first save).
    ...card(contractRoutes()),
    name: 'hr-contract-card',
  },
  {
    // The contract of a card that was entered on the card: the terms, the number of the register row and
    // the state of that row.
    ...card(contractRoutes({ saved: true })),
    name: 'hr-contract-card-saved',
  },
  {
    // T-5366: the signer is a deputy whose power of attorney has run out: the warning under the field.
    ...card(contractRoutes({ saved: true, signer: 'deputy' })),
    name: 'hr-contract-card-signer-expired',
  },
  {
    // T-5366: a chosen signer whose period does not cover the date of the contract stays chosen.
    ...card(contractRoutes({ saved: true, signer: 'period' })),
    name: 'hr-contract-card-signer-period',
  },
  {
    // T-5366: the company of the employee has no signer.
    ...card(contractRoutes({ saved: true, signer: 'none' })),
    name: 'hr-contract-card-signer-none',
  },
  {
    // T-5366: a row posted before the signer was stored: the main signer of the date signs.
    ...card(contractRoutes({ saved: true, signer: 'by-date' })),
    name: 'hr-contract-card-signer-by-date',
  },
  {
    // The save is refused: the form is filled with the terms of the saved contract, the save is pressed
    // and the refusal of the server stands under the field it names (the salary).
    ...card(contractRoutes({ saved: true, refuse: true }), { press: true }),
    name: 'hr-contract-card-refused',
  },
  {
    // T-5427: an empty save: every wrong field at the field and in the summary that takes the focus.
    ...card(contractRoutes(), { press: true }),
    name: 'hr-contract-card-empty-save',
  },
  {
    // The card of a dismissed employee: the terms of the contract and no save button (the card is
    // read-only, the server refuses the write of a dismissed card).
    ...card(dismissedRoutes()),
    name: 'hr-contract-card-dismissed',
  },
  {
    // REQ-971: the open list of the position picker of the labour contract.
    ...card(contractRoutes({ saved: true })),
    name: 'hr-picker-contract-position',
    render: () => (
      <OpenPicker name="hr-contract-position">
        {page(<HrEmployeesPage employeeId="card-1" initialTab="contract" />)}
      </OpenPicker>
    ),
  },
]
