/** Harness fixtures for the Official forms admin screen (T-1983, form-template editor S5).
 *  One screen name per state (the screenshot tool names files without the state). The pre-selected form, the upload,
 *  the dialog and the on-mount submits are HARNESS-ONLY props of the page (the tool cannot click). */
import { lazy, Suspense, type ReactElement } from 'react'
import { Route, Routes } from 'react-router-dom'
import { AuthContext, type AuthContextValue } from '@/auth/AuthContext'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import { P, RequirePermission } from '@/auth/access'
import type { AccessState } from '@/auth/access/types'
import OfficialFormTemplatesPage, {
  type OfficialFormTemplatesPageProps,
} from '@/pages/admin/official-forms/OfficialFormTemplatesPage'
import type { OfficialFormTemplateMeta, TemplateConstant, TemplateRefusal } from '@/api/officialFormTemplates'
import type { UserSession } from '@/types/api'
import { BrandingProvider } from '@/theming/BrandingProvider'
import { LayoutPrefsProvider } from '@/hooks/useLayoutPrefs'
import type { FixtureRoute, HarnessScreen } from '../types'
import { makeRoutes } from './layoutBase'

// Lazy: the real shell reads `window` at import (node-environment harness tests import the registry).
const AppShell = lazy(() => import('@/components/layout/AppShell').then((m) => ({ default: m.AppShell })))

const AUTH: AuthContextValue = {
  session: {
    token: 'harness.' + btoa(JSON.stringify({ sub: 'harness-id' })) + '.sig',
    tenant_id: 'harness-tenant',
    display_name: 'Harness Admin',
    loginSource: 'oidc',
    tenant_slug: 'harness',
    tenant_display_name: 'Harness Co',
    tenant_type: 'production',
  } as UserSession,
  isAuthenticated: true,
  isLoading: false,
  login: () => undefined,
  logout: () => undefined,
  setSession: () => undefined,
} as unknown as AuthContextValue

const ACCESS: AccessState = {
  status: 'ready',
  info: { roles: [], platform_tenant: false, permissions: ['OfficialFormTemplatesManage', 'MyAccessRead'] },
}
const ACCESS_DENIED: AccessState = { status: 'ready', info: { roles: [], platform_tenant: false, permissions: ['MyAccessRead'] } }

const ID = (n: number) => `00000000-0000-4000-8000-0000000000${String(n).padStart(2, '0')}`
const base = {
  byte_size: 18_400,
  sha256: 'a'.repeat(64),
  created_by: null,
  activated_by: null,
  updated_at: '2026-11-10T09:00:00Z',
  /** The standard the copy was made from (REQ-944): the 64-hex of the starter as shipped, or
   *  'unknown'. The flag is true when the standard of that copy is behind the standard of today. */
  standard_version: 'a'.repeat(64),
  standard_outdated: false,
}
const z1 = (n: number, over: Partial<OfficialFormTemplateMeta>): OfficialFormTemplateMeta => ({
  ...base,
  id: ID(n),
  form: 'z1',
  locale: 'ru',
  version_no: n,
  status: 'retired',
  rollback_of: null,
  activated_at: null,
  retired_at: null,
  reason_code: null,
  inserted_at: '2026-11-01T09:00:00Z',
  ...over,
})
const ROWS: OfficialFormTemplateMeta[] = [
  z1(4, { status: 'draft', inserted_at: '2026-11-12T09:00:00Z' }),
  z1(3, { status: 'active', activated_at: '2026-11-10T09:00:00Z', reason_code: 'layout_change', inserted_at: '2026-11-09T09:00:00Z' }),
  z1(2, { activated_at: '2026-11-05T09:00:00Z', retired_at: '2026-11-10T09:00:00Z', reason_code: 'superseded', inserted_at: '2026-11-04T09:00:00Z' }),
  z1(1, { activated_at: '2026-11-02T09:00:00Z', retired_at: '2026-11-05T09:00:00Z', reason_code: 'go_live', inserted_at: '2026-11-01T09:00:00Z' }),
  z1(1, { id: ID(11), locale: 'default', status: 'draft', rollback_of: ID(1), inserted_at: '2026-11-11T09:00:00Z' }),
  { ...z1(1, { locale: 'kk', status: 'draft', inserted_at: '2026-11-11T10:00:00Z' }), id: ID(12), form: 'da3' },
  // T-5163 (REQ-944): the standard of the current copy of a form, one form per state of the
  // line the list shows: behind the standard, not known, up to date, and a form whose copies are
  // all retired (it has no current copy, so the list says nothing about a standard for it).
  {
    ...base,
    id: ID(21),
    form: 'da1',
    locale: 'default',
    version_no: 1,
    status: 'active',
    rollback_of: null,
    activated_at: '2026-11-10T09:00:00Z',
    retired_at: null,
    reason_code: 'layout_change',
    inserted_at: '2026-11-09T09:00:00Z',
    standard_version: 'b'.repeat(64),
    standard_outdated: true,
  },
  {
    ...base,
    id: ID(22),
    form: 'da2',
    locale: 'default',
    version_no: 1,
    status: 'active',
    rollback_of: null,
    activated_at: '2026-11-10T09:00:00Z',
    retired_at: null,
    reason_code: 'first_template',
    inserted_at: '2026-11-09T09:00:00Z',
    standard_version: 'unknown',
    standard_outdated: false,
  },
  {
    ...base,
    id: ID(23),
    form: 'da3',
    locale: 'default',
    version_no: 1,
    status: 'active',
    rollback_of: null,
    activated_at: '2026-11-10T09:00:00Z',
    retired_at: null,
    reason_code: 'first_template',
    inserted_at: '2026-11-09T09:00:00Z',
  },
  {
    ...base,
    id: ID(24),
    form: 'da4',
    locale: 'default',
    version_no: 1,
    status: 'retired',
    rollback_of: null,
    activated_at: '2026-11-05T09:00:00Z',
    retired_at: '2026-11-10T09:00:00Z',
    reason_code: 'superseded',
    inserted_at: '2026-11-04T09:00:00Z',
    standard_version: 'b'.repeat(64),
    standard_outdated: true,
  },
  // T-5164 (REQ-944 part 5): the copies of the same form in the other two languages, so the button
  // of the new standard shows in every language of the harness (the copy the print reads is the one
  // of the language of the screen).
  {
    ...base,
    id: ID(25),
    form: 'da1',
    locale: 'ru',
    version_no: 1,
    status: 'active',
    rollback_of: null,
    activated_at: '2026-11-10T09:00:00Z',
    retired_at: null,
    reason_code: 'first_template',
    inserted_at: '2026-11-09T09:00:00Z',
    standard_version: 'b'.repeat(64),
    standard_outdated: true,
  },
  {
    ...base,
    id: ID(26),
    form: 'da1',
    locale: 'kk',
    version_no: 1,
    status: 'active',
    rollback_of: null,
    activated_at: '2026-11-10T09:00:00Z',
    retired_at: null,
    reason_code: 'first_template',
    inserted_at: '2026-11-09T09:00:00Z',
    standard_version: 'b'.repeat(64),
    standard_outdated: true,
  },
]

const REFUSALS: TemplateRefusal[] = [
  { code: 'tracked_change', rule: 'D4', place: { table: 1, row: 2, cell: 5 }, name: null, category: null },
  { code: 'field_code', rule: 'D4', place: { table: 2, row: 3, cell: 1 }, name: null, category: null },
  { code: 'macro_enabled', rule: 'D2', place: { part: 'word/vbaProject.bin' }, name: null, category: null },
  { code: 'future_rule', rule: 'D9', place: null, name: null, category: null },
]

// T-5365: the company's constants. 40 rows: two that replace a system value, the rest plain.
const constant = (n: number, over: Partial<TemplateConstant>): TemplateConstant => ({
  id: ID(n),
  name: `company_note_${n}`,
  value: `Value ${n}`,
  value_kk: null,
  value_ru: null,
  replaces_system_value: false,
  ...over,
})
const CONSTANTS: TemplateConstant[] = [
  constant(1, {
    name: 'signer_preamble',
    value: null,
    value_kk: 'Жарғы негізінде әрекет ететін директор атынан',
    value_ru: 'в лице директора, действующего на основании устава',
    replaces_system_value: true,
  }),
  constant(2, { name: 'work_schedule', value: '5/2, 09:00-18:00' }),
  constant(3, { name: 'org_name', value: null, value_kk: 'Үлгі ұйым', value_ru: 'Образец организации', replaces_system_value: true }),
  ...Array.from({ length: 37 }, (_, i) => constant(i + 4, {})),
]

interface Spec {
  constants?: TemplateConstant[]
  constantsGroup?: boolean
  rows?: OfficialFormTemplateMeta[]
  get?: { status: number; body?: unknown } | 'pending'
  post?: { status: number; body: unknown }
  props?: OfficialFormTemplatesPageProps
  denied?: boolean
  /** T-5472: the list says that Word forms also print as PDF. */
  wordPdf?: boolean
}

function routesOf(spec: Spec): FixtureRoute[] {
  const base = '/api/v1/documents/official-form-templates'
  // A 201 answer adds its row to the list the next GET returns (the screen refetches after an upload).
  const added: OfficialFormTemplateMeta[] = []
  const constantsBase = '/api/v1/documents/official-form-constants'
  return [
    {
      match: (path, method) => path === constantsBase && method === 'GET',
      reply: () => ({ status: 200, body: { constants: spec.constants ?? CONSTANTS } }),
    },
    {
      // The only write a shot makes: the refusal of a name with a capital letter and a dot.
      match: (path, method) => path === constantsBase && method === 'POST',
      reply: () => ({ status: 422, body: { status: 422, detail: 'constant refused', errors: [{ field: 'name', code: 'invalid_name' }] } }),
    },
    {
      match: (path, method) => path === base && method === 'GET',
      pending: spec.get === 'pending',
      reply: () =>
        spec.get && spec.get !== 'pending'
          ? { status: spec.get.status, body: spec.get.body ?? { status: spec.get.status, message: 'error' } }
          : {
              status: 200,
              body: {
                templates: [...added, ...(spec.rows ?? ROWS)],
                // T-5464: the labour contract is ONE Word file with a Kazakh and a Russian column, so
                // its Current line is ONE line naming the two languages. The server says it.
                print_languages: { hr_contract: ['ru', 'kk'] },
                ...(spec.wordPdf ? { word_pdf: true } : {}),
              },
            },
    },
    {
      match: (path, method) => path.startsWith(`${base}/fields/`) && method === 'GET',
      reply: () => ({
        status: 200,
        body: {
          form: 'z1',
          groups: [
            ...(spec.constantsGroup
              ? [{ group: 'constants', table: null, entries: [{ name: 'signer_preamble', placeholder: '{{signer_preamble}}', localized: ['{{signer_preamble.kk}}', '{{signer_preamble.ru}}'], caption: { ru: 'в лице директора', kk: 'директор атынан', en: 'represented by the director' } }] }]
              : []),
            { group: 'company', table: null, entries: [{ name: 'org_name', placeholder: '{{org_name}}', localized: ['{{org_name.kk}}', '{{org_name.ru}}'], caption: { ru: 'Организация', kk: 'Ұйым' } }] },
            { group: 'employee', table: null, entries: [{ name: 'employee_bank_bik', placeholder: '{{employee_bank_bik}}', localized: ['{{employee_bank_bik.kk}}', '{{employee_bank_bik.ru}}'], caption: { ru: 'БИК банка работника', kk: 'Қызметкер банкінің БСК', en: 'Employee bank BIC' } }] },
            { group: 'document', table: null, entries: [{ name: 'doc_number', placeholder: '{{doc_number}}', localized: ['{{doc_number.kk}}', '{{doc_number.ru}}'], caption: { ru: 'Номер', kk: 'Нөмір' } }] },
          ],
        },
      }),
    },
    {
      // T-5164 (REQ-944 part 5): the copy of the standard as it is shipped today, in the locale of
      // the copy that is behind. The answer is a DRAFT; nothing is activated.
      match: (path, method) => method === 'POST' && path.includes('/defaults/') && path.endsWith('/copy'),
      reply: () => {
        const row = { ...z1(9, { status: 'draft', version_no: 9, inserted_at: '2026-11-16T09:00:00Z' }) }
        added.push(row)
        return { status: 201, body: row }
      },
    },
    {
      // The retire of the copy that is behind: the row answers retired with the reason of the list.
      match: (path, method) => method === 'POST' && /\/[^/]+\/retire$/.test(path),
      reply: () => ({
        status: 200,
        body: { ...z1(3, { status: 'retired', reason_code: 'back_to_standard', retired_at: '2026-11-16T09:00:00Z' }) },
      }),
    },
    {
      match: (path, method) => path.startsWith(base) && method === 'POST',
      reply: () => {
        const reply = spec.post ?? {
          status: 201,
          body: {
            ...z1(5, { status: 'draft', inserted_at: '2026-11-15T09:00:00Z' }),
            summary: {
              warnings: [
                { code: 'unknown_name', name: 'emploee_name', place: { part: 'word/document.xml' } },
                { code: 'placeholder_not_filled', name: null, place: { part: 'word/header1.xml' } },
              ],
            },
          },
        }
        if (reply.status === 201) added.push(reply.body as OfficialFormTemplateMeta)
        return reply
      },
    },
  ]
}

function mkScreen(name: string, spec: Spec = {}): HarnessScreen {
  return {
    name,
    routes: routesOf(spec),
    render: ({ lang }): ReactElement => (
      <AuthContext.Provider value={AUTH}>
        <AccessStateProvider state={spec.denied ? ACCESS_DENIED : ACCESS}>
          <RequirePermission permission={P.OfficialFormTemplatesManage}>
            <OfficialFormTemplatesPage locale={lang} {...spec.props} />
          </RequirePermission>
        </AccessStateProvider>
      </AuthContext.Provider>
    ),
  }
}

/** T-5358: the list screen inside the REAL AppShell (the side menu), for the wide capture of a list screen. */
function mkShellScreen(name: string, spec: Spec): HarnessScreen {
  return {
    name,
    // T-5426: mounts AppShell itself, so HarnessPage draws no second frame around it.
    frame: 'own',
    routes: [
      ...makeRoutes(null),
      { match: (path) => path === '/api/v1/me/modules', reply: () => ({ status: 200, body: { installed_modules: [] } }) },
      { match: (path) => path === '/api/v1/me/menu', reply: () => ({ status: 200, body: { modules: [], items: [] } }) },
      ...routesOf(spec),
    ],
    initialPath: '/admin/official-forms',
    render: ({ lang }): ReactElement => (
      <AuthContext.Provider value={AUTH}>
        <BrandingProvider>
          <AccessStateProvider state={ACCESS}>
            <LayoutPrefsProvider>
              <Suspense fallback={null}>
                <Routes>
                  <Route element={<AppShell />}>
                    <Route path="/admin/official-forms" element={<OfficialFormTemplatesPage locale={lang} {...spec.props} />} />
                  </Route>
                </Routes>
              </Suspense>
            </LayoutPrefsProvider>
          </AccessStateProvider>
        </BrandingProvider>
      </AuthContext.Provider>
    ),
  }
}

const FILE = () => new File([new Uint8Array([80, 75, 3, 4])], 'my-z1.docx')
const refused = (body: unknown) => ({ status: 422, body })
const REFUSED = { status: 422, detail: 'template refused', refusals: REFUSALS }

export const officialFormTemplatesScreens: HarnessScreen[] = [
  // T-5365: the Constants tab with 40 rows, with none, a row open, a refused save and the delete question;
  // and the Constants group of the fields list of a form.
  mkScreen('official-forms-constants', { props: { initialTab: 'constants' } }),
  mkScreen('official-forms-constants-empty', { constants: [], props: { initialTab: 'constants' } }),
  mkScreen('official-forms-constants-edit', { props: { initialTab: 'constants', initialConstant: ID(1) } }),
  mkScreen('official-forms-constants-refused', { props: { initialTab: 'constants', initialConstant: 'new', initialConstantName: 'Signer.Preamble', submitConstantOnMount: true } }),
  mkScreen('official-forms-constants-delete', { props: { initialTab: 'constants', initialConstant: ID(2), initialConstantDelete: true } }),
  mkScreen('official-forms-constants-fields', { constantsGroup: true, props: { initialSelectedKey: 'z1' } }),
  mkScreen('official-forms-first-use', { rows: [], props: { initialSelectedKey: 'da1' } }),
  // T-5164 (REQ-944 part 5): the copy of a form whose standard moved: the panel offers the new
  // standard in one click and says what the print does until the new draft is activated.
  mkScreen('official-forms-new-standard', { props: { initialSelectedKey: 'da1' } }),
  // T-4544: an HR order form of the list (the print of a bonus order), the tenant's own copy of it.
  mkScreen('official-forms-hr-order', { props: { initialSelectedKey: 'hr_order_bonus' } }),
  // T-4437: the hiring order of the list (one of the three hiring forms this task ships). The
  // screen shows the code and the name of the form, so the shot carries the new names of the
  // catalog of the screen.
  mkScreen('official-forms-hr-hire', { props: { initialSelectedKey: 'hr_order_hire' } }),
  // T-4592: the register of the HR order series (the printed list of the orders of one series),
  // selected: the screen shows the code and the name of the form.
  mkScreen('official-forms-hr-register', { props: { initialSelectedKey: 'hr_order_register' } }),
  // T-4437 (the rework): the tax-deduction statement of the list, selected: its name in the
  // catalog of the screen is the name of the employee's own statement.
  mkScreen('official-forms-hr-tax', { props: { initialSelectedKey: 'hr_tax_ded' } }),
  // T-4437 (the gui review): the hiring application of the list, selected. Its row stands below
  // the fold of the list (the list is a scroll container), so the detail header is the place
  // where a shot shows its code and its name.
  mkScreen('official-forms-hr-app', { props: { initialSelectedKey: 'hr_app_hire' } }),
  // T-4415: the month sheet (the print of the working-hours sheet), the month sheet of the list.
  mkScreen('official-forms-hr-timesheet', { props: { initialSelectedKey: 'hr_timesheet' } }),
  // T-4459: the leave order of the list (one of the two leave forms this task ships). The screen
  // shows the code and the name of the form, so the shot carries the new names of the catalog of
  // the screen.
  mkScreen('official-forms-hr-leave', { props: { initialSelectedKey: 'hr_order_leave' } }),
  // T-4453: one of the four dismissal forms, selected (the longest name and code of the four).
  mkScreen('official-forms-hr-dismissal', { props: { initialSelectedKey: 'hr_order_dismissal_probation' } }),
  // T-4438: the labour contract of the list, selected. Its row stands below the fold of the
  // list too, so the detail header is the place where a shot shows its code and its name.
  mkScreen('official-forms-hr-contract', { props: { initialSelectedKey: 'hr_contract' } }),
  mkShellScreen('official-forms-hr-contract-shell', { props: { initialSelectedKey: 'hr_contract' } }),
  // T-5472: the converter on: no "Word only" sentence.
  mkShellScreen('official-forms-word-pdf-shell', { wordPdf: true, props: { initialSelectedKey: 'hr_contract' } }),
  // T-4438: the personal sheet of the list, selected (the same reason).
  mkScreen('official-forms-hr-pers-sheet', { props: { initialSelectedKey: 'hr_pers_sheet' } }),
  // T-4591: the three time orders of the list (work on a day off, overtime and a business trip).
  // The screen shows the code and the name of the selected form, so the shot carries the new
  // names of the catalog of the screen.
  mkScreen('official-forms-hr-weekend', { props: { initialSelectedKey: 'hr_order_weekend_work' } }),
  mkScreen('official-forms-hr-overtime', { props: { initialSelectedKey: 'hr_order_overtime' } }),
  mkScreen('official-forms-hr-trip', { props: { initialSelectedKey: 'hr_order_business_trip' } }),
  // T-4775 (H8-1): the transfer order of the list (the order on the transfer of an employee),
  // selected. The screen shows the code and the name of the selected form, so the shot carries
  // the new names of the catalog of the screen.
  mkScreen('official-forms-hr-transfer', { props: { initialSelectedKey: 'hr_order_transfer' } }),
  // T-4832 (H9, the print of the working calendar): the working calendar of the list, selected.
  // The screen shows the code and the name of the form, so the shot carries the new names of the
  // catalog of the screen.
  mkScreen('official-forms-hr-calendar', { props: { initialSelectedKey: 'hr_working_calendar' } }),
  // T-5077 (REQ-934 part 1): the batch report of the MES module, selected. The screen shows the
  // code and the name of the form, so the shot carries the new names of the registry.
  mkScreen('official-forms-mes-batch-report', { props: { initialSelectedKey: 'mes_batch_report' } }),
  // T-5505: the certificate of quality of a lot, the second form of the MES module, selected. The
  // screen shows the code and the name of the form, so the shot carries the new names of the registry.
  mkScreen('official-forms-mes-certificate', { props: { initialSelectedKey: 'mes_certificate' } }),
  // T-5077 (the gui review): the list of the shipped forms with NOTHING selected. The MES form
  // is the last row of the list (the module group is the last one), so a shot of the list shows
  // it only when the whole list is in the shot. Under 900 px the record REPLACES the list, so
  // this screen is the one that shows the list on a narrow host.
  mkScreen('official-forms-mes-full-list', {}),
  mkScreen('official-forms-history', { props: { initialSelectedKey: 'z1' } }),
  mkScreen('official-forms-upload', { props: { initialSelectedKey: 'z1', initialUploadOpen: true, initialFile: FILE() } }),
  mkScreen('official-forms-refused', {
    post: refused(REFUSED),
    props: { initialSelectedKey: 'z1', initialUploadOpen: true, initialFile: FILE(), submitUploadOnMount: true },
  }),
  mkScreen('official-forms-accepted', {
    props: { initialSelectedKey: 'z1', initialUploadOpen: true, initialFile: FILE(), submitUploadOnMount: true },
  }),
  mkScreen('official-forms-activate', {
    props: { initialSelectedKey: 'z1', initialDialog: { action: 'activate', id: ID(4) }, initialReason: 'layout_change' },
  }),
  mkScreen('official-forms-activate-refused', {
    post: refused(REFUSED),
    props: { initialSelectedKey: 'z1', initialDialog: { action: 'activate', id: ID(4) }, initialReason: 'correction', submitDialogOnMount: true },
  }),
  mkScreen('official-forms-retire', {
    props: { initialSelectedKey: 'z1', initialDialog: { action: 'retire', id: ID(3) }, initialReason: 'back_to_standard' },
  }),
  mkScreen('official-forms-rollback', {
    props: { initialSelectedKey: 'z1', initialDialog: { action: 'rollback', id: ID(2) }, initialReason: 'new_version_wrong' },
  }),
  mkScreen('official-forms-conflict', {
    post: { status: 409, body: { status: 409, detail: 'only a retired template that was once active can be rolled back to' } },
    props: { initialSelectedKey: 'z1', initialDialog: { action: 'rollback', id: ID(2) }, initialReason: 'new_version_wrong', submitDialogOnMount: true },
  }),
  mkScreen('official-forms-copy-dialog', { props: { initialSelectedKey: 'z1', initialCopyOpen: true } }),
  mkScreen('official-forms-copy-error', {
    props: { initialSelectedKey: 'z1', initialCopyOpen: true, initialCopyError: 'officialForms.error.generic' },
  }),
  mkScreen('official-forms-loading', { get: 'pending' }),
  mkScreen('official-forms-error', { get: { status: 500 } }),
  mkScreen('official-forms-denied', { denied: true }),
  // T-4733 (GH 3860): the three stock acts of the list (the transfer, the hand over and the
  // return), each selected. The screen shows the code and the name of the selected form, so the
  // shot carries the new names of the catalog of the screen.
  mkScreen('official-forms-stock-act-transfer', { props: { initialSelectedKey: 'stock_act_transfer' } }),
  mkScreen('official-forms-stock-act-hand-over', { props: { initialSelectedKey: 'stock_act_hand_over' } }),
  mkScreen('official-forms-stock-act-return', { props: { initialSelectedKey: 'stock_act_return' } }),
  // T-4734: the four asset acts of the list (the commission, the change of holder, the hand over
  // and the write-off), each selected. The screen shows the code and the name of the selected
  // form, so the shot carries the new names of the catalog of the screen.
  mkScreen('official-forms-asset-act-commission', { props: { initialSelectedKey: 'asset_act_commission' } }),
  mkScreen('official-forms-asset-act-change', { props: { initialSelectedKey: 'asset_act_change' } }),
  mkScreen('official-forms-asset-act-handover', { props: { initialSelectedKey: 'asset_act_handover' } }),
  mkScreen('official-forms-asset-act-writeoff', { props: { initialSelectedKey: 'asset_act_writeoff' } }),
]
