/** Harness fixtures of the org-structure screens (tasks S1, S2): legal companies, sites, the org unit tree, positions
 *  and employees.
 *  Plain invented data (the design repo's Gate A names); no real tenant, id or secret. The fake server honours
 *  the `active` and `deleted` filters of POST /api/v1/entities/query and answers by `entity_type`. */
import { useEffect, type ReactNode } from 'react'
import { AuthContext, type AuthContextValue } from '@/auth/AuthContext'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import type { AccessState } from '@/auth/access/types'
import LegalEntitiesPage from '@/modules/org/LegalEntitiesPage'
import PositionsPage from '@/modules/org/PositionsPage'
import EmployeesPage from '@/modules/org/EmployeesPage'
import SitesPage from '@/modules/org/SitesPage'
import UnitsPage from '@/modules/org/UnitsPage'
import type { EntityRecord, UserSession } from '@/types/api'
import type { FixtureRoute, HarnessLang, HarnessScreen, HarnessState } from './types'

const rec = (id: string, type: string, fields: Record<string, unknown>): EntityRecord => ({
  record_id: id,
  entity_type: type,
  field_values: { active: true, ...fields },
  deleted: false,
  entity_def_version: '1',
  last_event_global_seq: 1,
})

const LEGAL = [
  rec('le-1', 'org_legal_entity', { code: 'GATEA-LE1', name: 'Demo Holding LLP', bin: '163956876601', legal_address: 'Inventedland, Almaty, Invented street 1', name_kk: 'Demo Holding ЖШС', name_ru: 'ТОО Demo Holding', country: 'KZ', post_code: '050000', legal_address_kk: 'Алматы қ., Ойдан шығарылған көшесі, 1', legal_address_ru: 'г. Алматы, ул. Вымышленная, 1', contract_place_kk: 'Ойдан алынған қала', contract_place_ru: 'Выдуманный город', bank_name: 'Invented Bank', bank_bik: 'INVNKZKA', bank_account: 'KZ000000000000000000', contact_email: 'office@example.test' }),
  rec('le-2', 'org_legal_entity', { code: 'GATEA-LE2', name: 'Demo Service LLP', bin: '210940012345' }),
  rec('le-3', 'org_legal_entity', { code: 'GATEA-LE0', name: 'Old Trading LLP', bin: '050140001234', active: false }),
]
const SITES = [
  rec('s-1', 'org_site', { code: 'GATEA-S-ALA', name: 'Almaty office', legal_entity_id: 'le-1' }),
  rec('s-2', 'org_site', { code: 'GATEA-S-AST', name: 'Astana depot', legal_entity_id: 'le-2' }),
  rec('s-3', 'org_site', { code: 'GATEA-S-OLD', name: 'Karaganda yard', legal_entity_id: 'le-3', active: false }),
]
const unit = (id: string, code: string, name: string, le: string, site: string, parent?: string) =>
  rec(id, 'org_unit', { code, name, legal_entity_id: le, site_id: site, ...(parent ? { parent } : {}) })
const UNITS = [
  unit('u-ho', 'GATEA-OU-HO', 'Head office', 'le-1', 's-1'),
  unit('u-fin', 'GATEA-OU-FIN', 'Finance department', 'le-1', 's-1', 'u-ho'),
  unit('u-acc', 'GATEA-OU-ACC', 'Accounting', 'le-1', 's-1', 'u-fin'),
  unit('u-pay', 'GATEA-OU-PAY', 'Payroll group', 'le-1', 's-1', 'u-acc'),
  unit('u-it', 'GATEA-OU-IT', 'IT department', 'le-1', 's-1', 'u-ho'),
  unit('u-svc', 'GATEA-OU-SVC', 'Service company', 'le-2', 's-2'),
  unit('u-wh', 'GATEA-OU-WH', 'Warehouse team', 'le-2', 's-2', 'u-svc'),
  unit('u-wha', 'GATEA-OU-WHA', 'Warehouse shift A', 'le-2', 's-2', 'u-wh'),
  rec('u-old', 'org_unit', { code: 'GATEA-OU-OLD', name: 'Closed department', legal_entity_id: 'le-3', site_id: 's-3', active: false }),
]

const pos = (id: string, code: string, name: string, unitId: string, active = true, extra: Record<string, unknown> = {}) =>
  rec(id, 'org_position', { code, name, org_unit_id: unitId, active, ...extra })
const POSITIONS = [
  pos('p-acc', 'GATEA-POS-ACC', 'Chief accountant', 'u-acc', true, {
    name_kk: 'Бас бухгалтер',
    name_ru: 'Главный бухгалтер',
    materially_liable: true,
  }),
  pos('p-acc2', 'GATEA-POS-ACC2', 'Accountant', 'u-acc'),
  pos('p-pay', 'GATEA-POS-PAY', 'Payroll specialist', 'u-pay'),
  pos('p-it', 'GATEA-POS-IT', 'System administrator', 'u-it'),
  pos('p-wh', 'GATEA-POS-WH', 'Warehouse keeper', 'u-wha'),
  pos('p-old', 'GATEA-POS-OLD', 'Courier', 'u-wh', false),
]
const emp = (id: string, code: string, fullName: string, unitId: string, extra: Record<string, unknown> = {}) =>
  rec(id, 'org_employee', { code, full_name: fullName, org_unit_id: unitId, ...extra })
const EMPLOYEES = [
  emp('e-1', 'GATEA-E001', 'Aigerim Sarsenova', 'u-acc', { position_id: 'p-acc', user_id: 'usr-1' }),
  emp('e-2', 'GATEA-E002', 'Nurlan Bekov', 'u-acc', { position_id: 'p-acc2' }),
  emp('e-3', 'GATEA-E003', 'Dana Omarova', 'u-pay', { position_id: 'p-pay' }),
  emp('e-4', 'GATEA-E004', 'Timur Akhmetov', 'u-it', { position_id: 'p-it', user_id: 'usr-2' }),
  emp('e-5', 'GATEA-E005', 'Saule Kenzhebaeva', 'u-wha', { position_id: 'p-wh' }),
  emp('e-6', 'GATEA-E006', 'Marat Iskakov', 'u-wh', { active: false }),
]
const USERS = [
  { id: 'usr-1', display_name: 'Aigerim Sarsenova', email: 'aigerim@demo.invalid' },
  { id: 'usr-2', display_name: 'Timur Akhmetov', email: 'timur@demo.invalid' },
  { id: 'usr-3', display_name: 'Dana Omarova', email: 'dana@demo.invalid' },
]

interface Clause {
  field: string
  op: string
  value?: unknown
}

/** T-5364: the country of a company is picked from the `countries` dictionary. */
const COUNTRY = { dictionary: 'countries', code: 'KZ', names: { kk: 'Қазақстан', ru: 'Казахстан', en: 'Kazakhstan' }, origin: 'system', active: true, sort: 10, version: 1 }
const countriesRoute: FixtureRoute = {
  match: (path, method) => path.startsWith('/api/v1/dictionaries/countries') && method === 'GET',
  reply: (_state, path) => ({ status: 200, body: path.split('/').length > 5 ? COUNTRY : { items: [COUNTRY] } }),
}

function queryRoute(): FixtureRoute {
  return {
    match: (path, method) => method === 'POST' && path === '/api/v1/entities/query',
    reply: (state, _path, body) => {
      const b = (body ?? {}) as { entity_type?: string; filters?: Clause[] }
      const all = [...LEGAL, ...SITES, ...UNITS, ...POSITIONS, ...EMPLOYEES].filter(r => r.entity_type === b.entity_type)
      const onlyActive = (b.filters ?? []).some(f => f.field === 'active' && f.value === true)
      const items = state === 'empty' ? [] : all.filter(r => !onlyActive || r.field_values['active'] === true)
      return { status: 200, body: { items, next_cursor: null } }
    },
  }
}

function usersRoute(): FixtureRoute {
  return {
    match: (path, method) => method === 'GET' && path === '/api/v1/identity/users',
    reply: () => ({ status: 200, body: { items: USERS, next_cursor: null } }),
  }
}

const AUTH = {
  session: { token: 'harness', tenant_id: 'harness-tenant' } as unknown as UserSession,
  isAuthenticated: true,
  isLoading: false,
  loginSource: null,
} as unknown as AuthContextValue

const ACCESS: AccessState = {
  status: 'ready',
  info: { roles: [], platform_tenant: false, permissions: ['OrgStructureWrite', 'OrgEmployeesWrite'] },
}

/** Opens the record of the given tree row once it is on screen, so the screenshot shows the detail panel. */
function AutoOpen({ nodeId, active, then }: { nodeId: string; active: boolean; then?: string }) {
  useEffect(() => {
    if (!active || nodeId === '') return
    let frame = 0
    let tries = 0
    const clickThen = () => {
      const button = document.querySelector<HTMLElement>(`[data-testid="${then}"]`)
      if (button) button.click()
      else if (tries++ < 120) frame = requestAnimationFrame(clickThen)
    }
    const tick = () => {
      const row = document.querySelector<HTMLElement>(`.lf-tree__row[data-node-id="${nodeId}"]`)
      if (row) {
        row.click()
        if (then) frame = requestAnimationFrame(clickThen)
      } else if (tries++ < 120) frame = requestAnimationFrame(tick)
    }
    frame = requestAnimationFrame(tick)
    return () => cancelAnimationFrame(frame)
  }, [nodeId, active, then])
  return null
}

/** Types a text into the search field of the list, the way a user does it: the native setter and an
 *  `input` event on a controlled field. The text goes in as soon as the field is on screen (the field
 *  appears when the list has loaded), so the capture shows the filtered list. */
function TypeSearch({ text }: { text: string }) {
  useEffect(() => {
    let frame = 0
    let tries = 0
    const tick = () => {
      const input = document.querySelector<HTMLInputElement>('[data-testid="org-search"]')
      if (input) {
        Object.getOwnPropertyDescriptor(window.HTMLInputElement.prototype, 'value')?.set?.call(input, text)
        input.dispatchEvent(new Event('input', { bubbles: true }))
        return
      }
      if (tries++ < 600) frame = requestAnimationFrame(tick)
    }
    frame = requestAnimationFrame(tick)
    return () => cancelAnimationFrame(frame)
  }, [text])
  return null
}

function OrgHarness(props: {
  lang: HarnessLang
  state: HarnessState
  nodeId: string
  children: ReactNode
  then?: string
  /** The access state of the screen; the default one holds the two write atoms of the module. */
  access?: AccessState
}) {
  return (
    <AuthContext.Provider value={AUTH}>
      <AccessStateProvider state={props.access ?? ACCESS}>
        <>
          {props.children}
          <AutoOpen nodeId={props.nodeId} active={props.state === 'default'} then={props.then} />
        </>
      </AccessStateProvider>
    </AuthContext.Provider>
  )
}

export const orgLegal: HarnessScreen = {
  name: 'org-legal',
  routes: [queryRoute(), countriesRoute],
  render: ({ lang, state }) => (
    <OrgHarness lang={lang} state={state} nodeId="le-1">
      <LegalEntitiesPage />
    </OrgHarness>
  ),
}

export const orgSites: HarnessScreen = {
  name: 'org-sites',
  routes: [queryRoute()],
  render: ({ lang, state }) => (
    <OrgHarness lang={lang} state={state} nodeId="s-1">
      <SitesPage />
    </OrgHarness>
  ),
}

export const orgUnits: HarnessScreen = {
  name: 'org-units',
  routes: [queryRoute()],
  render: ({ lang, state }) => (
    <OrgHarness lang={lang} state={state} nodeId="u-acc">
      <UnitsPage />
    </OrgHarness>
  ),
}

export const orgPositions: HarnessScreen = {
  name: 'org-positions',
  routes: [queryRoute()],
  render: ({ lang, state }) => (
    <OrgHarness lang={lang} state={state} nodeId="p-acc">
      <PositionsPage />
    </OrgHarness>
  ),
}

export const orgEmployees: HarnessScreen = {
  name: 'org-employees',
  routes: [queryRoute(), usersRoute()],
  render: ({ lang, state }) => (
    <OrgHarness lang={lang} state={state} nodeId="e-1">
      <EmployeesPage />
    </OrgHarness>
  ),
}

/** The create-child form of the first unit: shows the legal company pre-filled with the parent's (task T-1181). */
export const orgUnitsNewChild: HarnessScreen = {
  name: 'org-units-new-child',
  routes: [queryRoute()],
  render: ({ lang, state }) => (
    <OrgHarness lang={lang} state={state} nodeId="u-acc" then="org-add-child">
      <UnitsPage />
    </OrgHarness>
  ),
}

/** Clicks the element once it is on screen (and, when `unless` is given, only while that one is not). */
function ClickWhenShown({ testId, unless }: { testId: string; unless?: string }) {
  useEffect(() => {
    let frame = 0
    let tries = 0
    const tick = () => {
      const button = document.querySelector<HTMLElement>(`[data-testid="${testId}"]`)
      if (button && !(unless && document.querySelector(`[data-testid="${unless}"]`))) button.click()
      else if (tries++ < 120) frame = requestAnimationFrame(tick)
    }
    frame = requestAnimationFrame(tick)
    return () => cancelAnimationFrame(frame)
  }, [testId, unless])
  return null
}

/** T-4554: an org with no legal company and no site (state `empty`); the create form shows the missing-references notice. */
export const orgUnitsMissingRefs: HarnessScreen = {
  name: 'org-units-missing-refs',
  routes: [queryRoute()],
  render: ({ lang, state }) => (
    <OrgHarness lang={lang} state={state} nodeId="">
      <UnitsPage />
      <ClickWhenShown testId="org-empty-create" />
    </OrgHarness>
  ),
}

/** T-4554: companies and sites exist, none picked yet: the notice without the links. */
export const orgUnitsRefsUnpicked: HarnessScreen = {
  name: 'org-units-refs-unpicked',
  routes: [queryRoute()],
  render: ({ lang, state }) => (
    <OrgHarness lang={lang} state={state} nodeId="">
      <UnitsPage />
      <ClickWhenShown testId="org-create" />
    </OrgHarness>
  ),
}

/** T-4554: the create of a child unit answered 404 (a reference is gone): the form stays and says so. */
export const orgUnitsCreate404: HarnessScreen = {
  name: 'org-units-create-404',
  routes: [
    queryRoute(),
    {
      match: (path, method) => method === 'POST' && path === '/api/v1/modules/org/units',
      reply: () => ({ status: 404, body: { code: 'problems/not-found', title: 'Not found', status: 404 } }),
    },
  ],
  render: ({ lang, state }) => (
    <OrgHarness lang={lang} state={state} nodeId="u-acc" then="org-add-child">
      <UnitsPage />
      {/* the create form has no "add child" action: Save is clicked only once that form is the one on screen */}
      <ClickWhenShown testId="org-save" unless="org-add-child" />
    </OrgHarness>
  ),
}

/** The create form of each page, opened from the list: the permanent-value line shows BEFORE saving (T-5125). */
const createForm = (name: string, routes: HarnessScreen['routes'], page: ReactNode): HarnessScreen => ({
  name,
  routes,
  render: ({ lang, state }) => (
    <OrgHarness lang={lang} state={state} nodeId="">
      {page}
      <ClickWhenShown testId="org-create" />
    </OrgHarness>
  ),
})
export const orgCreateScreens: HarnessScreen[] = [
  createForm('org-legal-create', [queryRoute()], <LegalEntitiesPage />),
  createForm('org-sites-create', [queryRoute()], <SitesPage />),
  createForm('org-positions-create', [queryRoute()], <PositionsPage />),
  createForm('org-employees-create', [queryRoute(), usersRoute()], <EmployeesPage />),
]

/** The same screens with nothing open (list only): narrow screens show the list, not the empty detail panel (T-1183). */
const listOnly = (name: string, routes: HarnessScreen['routes'], page: ReactNode): HarnessScreen => ({
  name,
  routes,
  render: ({ lang, state }) => (
    <OrgHarness lang={lang} state={state} nodeId="">
      {page}
    </OrgHarness>
  ),
})
export const orgListScreens: HarnessScreen[] = [
  listOnly('org-legal-list', [queryRoute()], <LegalEntitiesPage />),
  listOnly('org-sites-list', [queryRoute()], <SitesPage />),
  listOnly('org-units-list', [queryRoute()], <UnitsPage />),
  listOnly('org-positions-list', [queryRoute()], <PositionsPage />),
  listOnly('org-employees-list', [queryRoute(), usersRoute()], <EmployeesPage />),
]

/** The list of the employees with a typed search that matches a row: the field holds the text and the
 *  clear button is there (T-5119). */
export const orgEmployeesSearch: HarnessScreen = {
  name: 'org-employees-search',
  routes: [queryRoute(), usersRoute()],
  render: ({ lang, state }) => (
    <OrgHarness lang={lang} state={state} nodeId="">
      <EmployeesPage />
      <TypeSearch text="Aigerim" />
    </OrgHarness>
  ),
}

/** The list of the employees with a typed search that matches nothing: the "no match" state (T-5119). */
export const orgEmployeesNoMatch: HarnessScreen = {
  name: 'org-employees-no-match',
  routes: [queryRoute(), usersRoute()],
  render: ({ lang, state }) => (
    <OrgHarness lang={lang} state={state} nodeId="">
      <EmployeesPage />
      <TypeSearch text="zzz" />
    </OrgHarness>
  ),
}

/** The entity query route for the org screens, exported so shell-based fixtures can reuse the data. */
export const orgQueryRoutes: FixtureRoute[] = [queryRoute(), usersRoute()]

/** REQ-959: the empty pickers of the forms of a site, of a position and of an employee. The harness
 *  state `empty` is a tenant with no legal company, no org unit, no position and no user, so every
 *  picker of those forms has nothing to choose: it says what is missing and links to the screen that
 *  creates it. The screen of the employee holds the users atom, so its user picker draws the link. */
const ACCESS_WITH_USERS: AccessState = {
  status: 'ready',
  info: {
    roles: [],
    platform_tenant: false,
    permissions: ['OrgStructureWrite', 'OrgEmployeesWrite', 'UsersGroupsRolesManage'],
  },
}

/** The users of the empty state: there is no user to link. */
const usersRouteEmpty: FixtureRoute = {
  match: (path, method) => method === 'GET' && path === '/api/v1/identity/users',
  reply: () => ({ status: 200, body: { items: [], next_cursor: null } }),
}

/** REQ-959: a tenant with one org unit and no position in it. The unit is chosen in the form (the
 *  filter of the list holds it), so the position picker can say what is missing about that unit. */
const queryRouteOneUnit: FixtureRoute = {
  match: (path, method) => method === 'POST' && path === '/api/v1/entities/query',
  reply: (_state, _path, body) => {
    const b = (body ?? {}) as { entity_type?: string }
    const items = b.entity_type === 'org_unit' ? [UNITS[2]] : []
    return { status: 200, body: { items, next_cursor: null } }
  },
}

/** Sets the unit filter of the list to a unit and opens the create form: the form then holds that
 *  unit (the filter of the list is its preset). The two steps are a frame apart: the form opens
 *  after the filter has been applied, so that the preset is the unit and not the old filter. */
function OpenFormWithUnitFilter({ unit }: { unit: string }) {
  useEffect(() => {
    let frame = 0
    let tries = 0
    let applied = false
    const tick = () => {
      if (!applied) {
        // the filter is the shared picker: focus opens its list, the row of the unit is clicked
        const input = document.querySelector<HTMLInputElement>('[data-testid="org-field-unit_filter-input"]')
        const option = document.querySelector<HTMLElement>(`[data-testid="org-field-unit_filter-option-${unit}"]`)
        if (option) {
          option.click()
          input?.blur()
          applied = true
        } else input?.focus()
        if (tries++ < 600) frame = requestAnimationFrame(tick)
        return
      }
      const button = document.querySelector<HTMLElement>('[data-testid="org-create"]')
      if (button) button.click()
      else if (tries++ < 600) frame = requestAnimationFrame(tick)
    }
    frame = requestAnimationFrame(tick)
    return () => cancelAnimationFrame(frame)
  }, [unit])
  return null
}

/** REQ-966: presses `first` (the action that opens the form) and then opens the list of a picker the way a
 *  person does, by its focus; a `term` is typed into it, so the capture shows the list or "nothing found". */
function OpenPicker({ name, first, term }: { name: string; first: string; term?: string }) {
  useEffect(() => {
    let frame = 0
    let tries = 0
    let pressed = false
    const tick = () => {
      const input = document.querySelector<HTMLInputElement>(`[data-testid="org-field-${name}-input"]`)
      if (input && !input.disabled) {
        input.focus()
        input.click()
        if (term !== undefined) {
          Object.getOwnPropertyDescriptor(window.HTMLInputElement.prototype, 'value')?.set?.call(input, term)
          input.dispatchEvent(new Event('input', { bubbles: true }))
        }
        return
      }
      if (!pressed) {
        const button = document.querySelector<HTMLElement>(`[data-testid="${first}"]`)
        if (button) {
          button.click()
          pressed = true
        }
      }
      if (tries++ < 600) frame = requestAnimationFrame(tick)
    }
    frame = requestAnimationFrame(tick)
    return () => cancelAnimationFrame(frame)
  }, [name, first, term])
  return null
}

const pickerScreen = (name: string, page: ReactNode, picker: ReactNode, nodeId = '', then?: string): HarnessScreen => ({
  name,
  routes: [queryRoute(), usersRoute()],
  render: ({ lang, state }) => (
    <OrgHarness lang={lang} state={state} nodeId={nodeId} then={then}>
      {page}
      {picker}
    </OrgHarness>
  ),
})

export const orgEmptyPickerScreens: HarnessScreen[] = [
  pickerScreen('org-employees-picker-open', <EmployeesPage />, <OpenPicker name="org_unit_id" first="org-create" />),
  pickerScreen('org-employees-picker-nomatch', <EmployeesPage />, <OpenPicker name="org_unit_id" first="org-create" term="zzz" />),
  pickerScreen('org-employees-transfer', <EmployeesPage />, null, 'e-1', 'org-transfer-open'),
  // REQ-966 (T-5398): the list of a picker inside a dialog. The list of the picker is portaled to the body
  // of the page, so it stands on a layer of its own: without it the list opened behind the scrim of the
  // dialog and the row could not be chosen (the fix is the layer of the popup, base.css).
  pickerScreen('org-employees-transfer-picker', <EmployeesPage />, <OpenPicker name="transfer_unit" first="org-transfer-open" />, 'e-1', 'org-transfer-open'),
  {
    name: 'org-sites-empty-refs',
    routes: [queryRoute()],
    render: ({ lang, state }) => (
      <OrgHarness lang={lang} state={state} nodeId="">
        <SitesPage />
        <ClickWhenShown testId="org-empty-create" />
      </OrgHarness>
    ),
  },
  {
    name: 'org-positions-empty-refs',
    routes: [queryRoute()],
    render: ({ lang, state }) => (
      <OrgHarness lang={lang} state={state} nodeId="">
        <PositionsPage />
        <ClickWhenShown testId="org-empty-create" />
      </OrgHarness>
    ),
  },
  {
    name: 'org-employees-empty-refs',
    routes: [queryRoute(), usersRouteEmpty],
    render: ({ lang, state }) => (
      <OrgHarness lang={lang} state={state} nodeId="" access={ACCESS_WITH_USERS}>
        <EmployeesPage />
        <ClickWhenShown testId="org-empty-create" />
      </OrgHarness>
    ),
  },
  {
    // the same form with an org unit chosen: the position picker says what is missing about that unit
    name: 'org-employees-empty-position',
    routes: [queryRouteOneUnit, usersRouteEmpty],
    render: ({ lang, state }) => (
      <OrgHarness lang={lang} state={state} nodeId="" access={ACCESS_WITH_USERS}>
        <EmployeesPage />
        <OpenFormWithUnitFilter unit="u-acc" />
      </OrgHarness>
    ),
  },
]

/** REQ-959: the hint state. The lists hold records and nothing is chosen in the create form, so the
 *  Save is blocked and the field says why (org.*.refMissing). */
export const orgMissingHintScreens: HarnessScreen[] = [
  {
    name: 'org-sites-ref-missing',
    routes: [queryRoute()],
    render: ({ lang, state }) => (
      <OrgHarness lang={lang} state={state} nodeId="">
        <SitesPage />
        <ClickWhenShown testId="org-create" />
      </OrgHarness>
    ),
  },
  {
    name: 'org-positions-ref-missing',
    routes: [queryRoute()],
    render: ({ lang, state }) => (
      <OrgHarness lang={lang} state={state} nodeId="">
        <PositionsPage />
        <ClickWhenShown testId="org-create" />
      </OrgHarness>
    ),
  },
  {
    name: 'org-employees-ref-missing',
    routes: [queryRoute(), usersRoute()],
    render: ({ lang, state }) => (
      <OrgHarness lang={lang} state={state} nodeId="" access={ACCESS_WITH_USERS}>
        <EmployeesPage />
        <ClickWhenShown testId="org-create" />
      </OrgHarness>
    ),
  },
]
