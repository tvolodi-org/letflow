/** Harness fixtures of the employee screens (HR slice H1, build row W2; BP-HR-03): the list of the cards, the
 *  empty list, the create form, the card and the change log of the card. Invented employees only (D-261):
 *  no name of a real person is in this file. Own file (one registry line). */
import { signerChoicesRoute } from './hrSignerChoices'
import { lazy, Suspense, useEffect, useRef, type ReactElement } from 'react'
import { useIntl } from 'react-intl'
import { Route, Routes } from 'react-router-dom'
import { AuthContext, type AuthContextValue } from '@/auth/AuthContext'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import { BrandingProvider } from '@/theming/BrandingProvider'
import { LayoutPrefsProvider } from '@/hooks/useLayoutPrefs'
import { ToastContainer } from '@/components/ui/Toast'
import { dismissToast, getToastSnapshot, useToast } from '@/hooks/useToast'
import { HrDismissalTab } from '@/modules/hr/HrDismissal'
import { openDismissal } from '@/modules/hr/hrDismissal.api'
import HrEmployeesPage from '@/modules/hr/HrEmployeesPage'
import HrOrderPage from '@/modules/hr/HrOrderPage'
import { HrIntlProvider } from '@/modules/hr/hrMessages'
import type { UserSession } from '@/types/api'
import { holdHarnessReady } from '../fixtureFetch'
import { OpenPicker } from './openPicker'
import type { FixtureRoute, HarnessScreen } from '../types'

const AppShell = lazy(() => import('@/components/layout/AppShell').then(m => ({ default: m.AppShell })))

/** An invented card of the company. */
const CARD = {
  record_id: 'card-1',
  personnel_number: '000001',
  org_unit_id: 'unit-1',
  position_id: 'pos-1',
  surname: 'Invented',
  name: 'Employee',
  patronymic: 'Testovich',
  gender: 'male',
  status: 'working',
  birth_date: '1990-01-15',
  citizenship: 'KZ',
  iin: '000000000001',
  registration_address: 'Invented Street 1',
  residence_address: 'Invented Street 1',
  personal_email: 'person@example.test',
  bank_name: 'Invented Bank',
  bank_bik: 'INVNKZKA',
  bank_account: 'KZ000000000000000000',
  family_data: 'Invented family',
  education: 'Invented education',
  pensioner: false,
  disability: false,
}

const CARDS = [CARD, { ...CARD, record_id: 'card-2', personnel_number: '000002', surname: 'Invented', name: 'Second' }]

/** A card with the long texts a user meets (the design system, rule 3: long text): a long surname, a long
 *  name and a long address, about 120 characters each. The values are invented (D-261) and deliberately
 *  long: the cell of the list and the value of the card wrap inside their column, nothing is cut. */
const LONG_CARD = {
  ...CARD,
  record_id: 'card-long',
  personnel_number: '000003',
  surname: 'Zayonchkovskiy-Petrovich-Alexandrovich-Nikolaevich-Maksimovich-Dominikovich-Stanislavovich-Vladimirovich-Antropovich',
  name: 'Aleksandrovna-Vladimirovna-Konstantinopolovna-Ekaterinovna-Mikhailovna-Antonovna-Belozerskovalnaya-Artemovna',
  patronymic: 'Inventedovich',
  registration_address:
    'Republic of Inventedland, Almaty region, Tbilisi microdistrict, Abylai avenue 12345678901234, apartment 98765432109876',
  residence_address:
    'Republic of Inventedland, Almaty region, Tbilisi microdistrict, Abylai avenue 12345678901234, apartment 98765432109876',
}

/** A dismissed card: read-only (design 4.2, В9). The screen says so and offers no change of the card. */
const DISMISSED_CARD = { ...CARD, record_id: 'card-dismissed', personnel_number: '000004', status: 'dismissed' }

/** T-4750: a card that is not working (a candidate): there is nobody to dismiss. The "New order" menu
 *  of the register opens the Dismissal tab of the card the officer picked, so the tab of such a card
 *  says why it is empty instead of showing nothing. */
const CANDIDATE_CARD = { ...CARD, record_id: 'card-candidate', personnel_number: '000008', status: 'candidate' }

/** T-4742: an archived card: read-only, with the archive banner (date and reason) and the Restore action. */
const ARCHIVED_CARD = {
  ...CARD,
  record_id: 'card-archived',
  personnel_number: '000007',
  archived: true,
  archived_at: '2026-12-18',
  archived_by: 'u-1',
  archive_reason: 'Made by mistake (invented)',
}

/** A working card with a probation (HR slice H3, build row B9; BP-HR-33): the block of the probation on the
 *  card offers the mark of the probation passed. Invented people only (D-261). */
const PROBATION_CARD = {
  ...CARD,
  record_id: 'card-probation',
  personnel_number: '000005',
  probation_end_date: '2026-06-15',
}

/** The same card after the mark: the block says the probation passed and offers no button any more. */
const PROBATION_PASSED_CARD = {
  ...PROBATION_CARD,
  record_id: 'card-probation-passed',
  personnel_number: '000006',
  probation_passed_date: '2026-06-15',
  probation_passed_by: 'u-1',
}

/** Every card of the company, as the list of the cards shows it. The states that open a card in the pane of the
 *  list serve this list too: the pane of the list is on the screen beside the card, and a list that answers
 *  nothing would show a false "that employee card does not exist" on it. */
const ALL_CARDS = [
  ...CARDS,
  LONG_CARD,
  DISMISSED_CARD,
  PROBATION_CARD,
  PROBATION_PASSED_CARD,
  ARCHIVED_CARD,
  CANDIDATE_CARD,
]

const UNIT = { record_id: 'unit-1', field_values: { name: 'Invented Unit', code: 'U-1' } }
const POSITION = { record_id: 'pos-1', field_values: { name: 'Invented Position', code: 'P-1' } }

const employeesRoute = (cards: unknown[]): FixtureRoute => ({
  // The list of the cards is a page: the request carries the page size and the cursor of the next page, so the
  // match reads the path without its query.
  match: (path, method) => path.split('?')[0] === '/api/v1/modules/hr/employees' && method === 'GET',
  reply: () => ({ status: 200, body: { items: cards, next_cursor: null } }),
})
const cardRoute: FixtureRoute = {
  match: (path, method) => path === '/api/v1/modules/hr/employees/card-1' && method === 'GET',
  reply: () => ({ status: 200, body: CARD }),
}
const secondCardRoute: FixtureRoute = {
  match: (path, method) => path === '/api/v1/modules/hr/employees/card-2' && method === 'GET',
  reply: () => ({ status: 200, body: CARDS[1] }),
}
/** A card with a probation (B9): the block of the probation on the card. */
const probationCardRoute: FixtureRoute = {
  match: (path, method) => path === '/api/v1/modules/hr/employees/card-probation' && method === 'GET',
  reply: () => ({ status: 200, body: PROBATION_CARD }),
}
/** The same card after the mark of the probation (B9). */
const probationPassedCardRoute: FixtureRoute = {
  match: (path, method) => path === '/api/v1/modules/hr/employees/card-probation-passed' && method === 'GET',
  reply: () => ({ status: 200, body: PROBATION_PASSED_CARD }),
}
const longCardRoute: FixtureRoute = {
  match: (path, method) => path === '/api/v1/modules/hr/employees/card-long' && method === 'GET',
  reply: () => ({ status: 200, body: LONG_CARD }),
}
const dismissedCardRoute: FixtureRoute = {
  match: (path, method) => path === '/api/v1/modules/hr/employees/card-dismissed' && method === 'GET',
  reply: () => ({ status: 200, body: DISMISSED_CARD }),
}
/** T-4750: a card that is not working (a candidate): the Dismissal tab of it says why it is empty. */
const candidateCardRoute: FixtureRoute = {
  match: (path, method) => path === '/api/v1/modules/hr/employees/card-candidate' && method === 'GET',
  reply: () => ({ status: 200, body: CANDIDATE_CARD }),
}
const archivedCardRoute: FixtureRoute = {
  match: (path, method) => path === '/api/v1/modules/hr/employees/card-archived' && method === 'GET',
  reply: () => ({ status: 200, body: ARCHIVED_CARD }),
}

/**
 * T-5085: the values of the four platform dictionaries the card of the employee uses (the picker shows the
 * name of the code; the card stores the code). Invented values (D-261): the country and the kinds are
 * invented names of real shapes, not real data.
 */
const DICTIONARY_VALUES: Record<string, unknown[]> = {
  countries: [
    {
      dictionary: 'countries',
      code: 'KZ',
      names: { kk: 'Қазақстан', ru: 'Казахстан', en: 'Kazakhstan' },
      origin: 'system',
      active: true,
      sort: 10,
      version: 1,
    },
  ],
  legal_document_types: [
    {
      dictionary: 'legal_document_types',
      code: 'passport',
      names: { kk: 'Азаматтан беру құжаты', ru: 'Удостоверение личности', en: 'Passport of a citizen' },
      origin: 'system',
      active: true,
      sort: 10,
      version: 1,
    },
  ],
  state_organizations: [
    {
      dictionary: 'state_organizations',
      code: 'mia',
      names: { kk: 'Ішкі мәселелер министрлігі', ru: 'Министерство внутренних дел', en: 'Ministry of Internal Affairs' },
      origin: 'system',
      active: true,
      sort: 10,
      version: 1,
    },
  ],
  education_levels: [
    {
      dictionary: 'education_levels',
      code: 'higher',
      names: { kk: 'Жоғары', ru: 'Высшее', en: 'Higher' },
      origin: 'system',
      active: true,
      sort: 10,
      version: 1,
    },
  ],
}

/** The read of the dictionaries: the list of one dictionary, and one value by its code (a value the tenant
 *  deactivated later stays readable). */
const dictionaryRoute: FixtureRoute = {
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
/** T-4742: the archive write refused. The body is the problem of the server (the reason code sits next to
 *  the detail of the problem, as `Letflow.Api.Error.serialise/1` sends it): the card was archived by another
 *  officer in the meantime, so the write of this one is refused. */
const archiveRefusedRoute: FixtureRoute = {
  match: (path, method) => path === '/api/v1/modules/hr/employees/card-1/archive' && method === 'POST',
  reply: () => ({
    status: 422,
    body: {
      type: 'about:blank',
      title: 'request refused',
      status: 422,
      detail: 'request refused',
      reason: 'already_archived',
    },
  }),
}
const historyRoute: FixtureRoute = {
  match: (path, method) => path === '/api/v1/modules/hr/employees/card-1/history' && method === 'GET',
  reply: () => ({
    status: 200,
    body: {
      items: [
        {
          field: 'residence_address',
          old_value: 'Invented Street 1',
          new_value: 'Invented Street 2',
          actor_id: 'u-1',
          actor_display_name: 'Invented Officer',
          changed_at: '2026-12-01T09:00:00Z',
        },
      ],
      truncated: false,
    },
  }),
}
const orgUnitRoute: FixtureRoute = {
  match: (path, method) => path === '/api/v1/entities/query' && method === 'POST',
  reply: (_state, _path, body) => ({
    status: 200,
    body: { items: (body as { entity_type?: string })?.entity_type === 'org_position' ? [POSITION] : [UNIT], next_cursor: null },
  }),
}

/** The lists of the units and of the positions are a part of the company: the read of the screen stops at its
 *  bound and the screen says so (owner checklist 15). The fixture answers a next page for ever, so the read
 *  of the hook reaches its bound. */
const orgUnitPagedRoute: FixtureRoute = {
  match: (path, method) => path === '/api/v1/entities/query' && method === 'POST',
  reply: (_state, _path, body) => ({
    status: 200,
    body: {
      items: (body as { entity_type?: string })?.entity_type === 'org_position' ? [POSITION] : [UNIT],
      next_cursor: 'next-page',
    },
  }),
}

/** The warning of the server after a create that another card of the company has the same full name (A-31).
 *  The create page fires this toast itself when the answer of the server carries the warning; the shot tool
 *  cannot press the Save button, so the fixture fires the same toast, in the language of the screen.
 *
 *  The toast of the shell closes itself after four seconds, while the shot tool takes its picture at a moment
 *  of its own: the fixture keeps ONE warning on the screen (the previous one is dismissed before the next is
 *  fired) instead of losing it before the picture. The picture is of the shell's own toast, unchanged. */
function ServerWarningToast(): ReactElement {
  const toast = useToast()
  const intl = useIntl()
  const message = intl.formatMessage({ id: 'hr.employees.warning.sameFullName' })
  useEffect(() => {
    let current: string | undefined
    const fire = () => {
      if (current) dismissToast(current)
      toast.warning(message)
      current = getToastSnapshot()[0]?.id
    }
    fire()
    const timer = window.setInterval(fire, 1500)
    return () => {
      window.clearInterval(timer)
      if (current) dismissToast(current)
    }
  }, [message, toast])
  return <ToastContainer />
}

/** Harness only: presses a control of the screen by its test id (a shot cannot click) and holds the ready
 *  signal until the screen has drawn the result of the press. T-4742: the open archive dialog of the card and
 *  the list with the "Show archived" switch on. */
function PressTestId({ testId, children }: { testId: string; children: ReactElement }): ReactElement {
  useEffect(() => {
    const release = holdHarnessReady()
    let stop = false
    let tries = 0
    const step = (): void => {
      if (stop) return
      const control = document.querySelector<HTMLElement>(`[data-testid="${testId}"]`)
      if (!control) {
        if (tries > 200) {
          release()
          return
        }
        tries += 1
        window.setTimeout(step, 50)
        return
      }
      control.click()
      window.setTimeout(release, 300)
    }
    step()
    return () => {
      stop = true
      release()
    }
  }, [testId])
  return children
}

const AUTH = {
  session: { token: 'harness', tenant_id: 'harness-tenant' } as unknown as UserSession,
  isAuthenticated: true,
} as unknown as AuthContextValue
const ACCESS = {
  status: 'ready' as const,
  info: { roles: [], platform_tenant: false, permissions: ['HrAccess'] },
}

/** The stand-in of the shell's content column. REQ-939 (SR-17): the real shell gives the employee screen the
 *  fluid column (the default page type of the shell is `data`), so this stand-in carries the same class:
 *  a preview of the screen in the capped column would show a layout the product no longer has on that path. */
const page = (element: ReactElement): ReactElement => (
  <AuthContext.Provider value={AUTH}>
    <AccessStateProvider state={ACCESS}>
      <div className="lf-main">
        <main className="lf-content lf-content--fluid">{element}</main>
      </div>
    </AccessStateProvider>
  </AuthContext.Provider>
)

/** A draft dismissal order of the invented employee (HR slice H4, build row H4-4). */
const dismissalOrderRoute: FixtureRoute = {
  match: (path, method) => path === '/api/v1/modules/hr/orders/order-dismissal' && method === 'GET',
  reply: () => ({
    status: 200,
    body: {
      record_id: 'order-dismissal',
      kind: 'dismissal',
      series: 'ls',
      state: 'draft',
      order_date: '2026-12-15',
      basis: 'Invented application of the employee',
      employees: ['card-1'],
      body: { type: 'agreement', last_working_day: '2026-12-31', application_id: 'doc-1', compensation_days: 5, compensation_amount: '100000' },
    },
  }),
}

/** Harness only: opens the archive dialog, writes a reason and presses the confirm, so that the screen shows
 *  the refusal of the write (T-4742: the write error is a state of the screen - the design system, rule 3). */
const archiveWriteRefused = async (): Promise<void> => {
  const wait = (ms: number): Promise<void> => new Promise(resolve => window.setTimeout(resolve, ms))
  const until = async (selector: string): Promise<HTMLElement | null> => {
    for (let tries = 0; tries < 60; tries += 1) {
      const control = document.querySelector<HTMLElement>(selector)
      if (control) return control
      await wait(50)
    }
    return null
  }
  const archive = await until('[data-testid="hr-employee-card-archive"]')
  archive?.click()
  const box = await until('textarea[name="hr-employee-archive-reason"]')
  if (!box) return
  Object.getOwnPropertyDescriptor(HTMLTextAreaElement.prototype, 'value')?.set?.call(
    box,
    'Card made by mistake (invented)',
  )
  box.dispatchEvent(new Event('input', { bubbles: true }))
  await wait(150)
  const confirm = await until('[data-testid="hr-employee-archive-dialog-confirm"]')
  confirm?.click()
  await wait(500)
}

/** Harness only: runs the script once per mount (also under StrictMode), holding the ready signal until it
 *  has finished (the pattern of the asset card fixture). */
function ArchiveWriteRefused({ children }: { children: ReactElement }): ReactElement {
  const running = useRef<Promise<void> | null>(null)
  useEffect(() => {
    const release = holdHarnessReady()
    running.current ??= archiveWriteRefused()
    void running.current.finally(() => window.setTimeout(release, 250))
    return release
  }, [])
  return children
}

/** A company with no unit and no position yet. */
const noOrgRoute: FixtureRoute = {
  match: (path, method) => path === '/api/v1/entities/query' && method === 'POST',
  reply: () => ({ status: 200, body: { items: [], next_cursor: null } }),
}

export const hrEmployeeScreens: HarnessScreen[] = [
  {
    // The tab "Dismissal" as the officer opens it: the type choice and the empty application (H4-4).
    name: 'hr-dismissal-application',
    initialPath: '/admin/hr/employees/card-1',
    routePattern: '/admin/hr/employees/:id',
    routes: [employeesRoute(ALL_CARDS), cardRoute, orgUnitRoute],
    render: () => page(<HrEmployeesPage employeeId="card-1" initialTab="dismissal" />),
  },
  {
    // T-4750: the dismissal tab opened at the form of its type (the "New order" menu of the register
    // opens the dismissal of a kind at that form).
    name: 'hr-dismissal-probation',
    initialPath: '/admin/hr/employees/card-1',
    routePattern: '/admin/hr/employees/:id',
    routes: [employeesRoute(ALL_CARDS), cardRoute, orgUnitRoute],
    render: () => (
      page(
        <HrEmployeesPage employeeId="card-1" initialTab="dismissal" initialDismissalType="probation_failed" />,
      )
    ),
  },
  {
    // T-4750: the Dismissal tab of a card that is not working (a candidate): there is nobody to
    // dismiss, so the pane says so instead of showing nothing. The "New order" menu of the register
    // opens this tab of the card the officer picked.
    name: 'hr-dismissal-not-working',
    initialPath: '/admin/hr/employees/card-candidate',
    routePattern: '/admin/hr/employees/:id',
    routes: [employeesRoute(ALL_CARDS), candidateCardRoute, orgUnitRoute],
    render: () => page(<HrEmployeesPage employeeId="card-candidate" initialTab="dismissal" />),
  },
  {
    // A saved draft of the notice of a negative probation result: approve or delete.
    name: 'hr-dismissal-notice-draft',
    routes: [signerChoicesRoute()],
    render: () =>
      page(
        <HrIntlProvider>
          <HrDismissalTab
            cardId="card-1"
            initialType="probation_failed"
            initialDocument={{ record_id: 'doc-2', kind: 'notice', state: 'draft', document_date: '2026-12-15' }}
          />
        </HrIntlProvider>,
      ),
  },
  {
    // The approved notice with its number: the fields of the draft order stand under it.
    name: 'hr-dismissal-notice-approved',
    routes: [signerChoicesRoute()],
    render: () =>
      page(
        <HrIntlProvider>
          <HrDismissalTab
            cardId="card-1"
            initialType="probation_failed"
            initialDocument={{ record_id: 'doc-2', kind: 'notice', state: 'approved', document_date: '2026-12-15', number: '7', signer_snapshot: { signer_id: 's-1', name: 'Invented Director', title: 'Директор', title_kk: 'Директор', basis: 'charter' } }}
          />
        </HrIntlProvider>,
      ),
  },
  {
    // The tab of a card that was left with a saved document, when the read of that document fails.
    name: 'hr-dismissal-load-error',
    routes: [
      {
        match: (path, method) => path === '/api/v1/modules/hr/dismissal-documents/doc-unreachable' && method === 'GET',
        reply: () => ({ status: 503, body: {} }),
      },
    ],
    render: () => {
      openDismissal('harness-tenant', 'card-unreachable').set({ type: 'agreement', id: 'doc-unreachable' })
      return page(
        <HrIntlProvider>
          <HrDismissalTab cardId="card-unreachable" />
        </HrIntlProvider>,
      )
    },
  },
  {
    // The draft dismissal order in the order screen.
    name: 'hr-dismissal-order',
    routes: [dismissalOrderRoute, cardRoute],
    render: () =>
      page(
        <HrIntlProvider>
          <HrOrderPage orderId="order-dismissal" />
        </HrIntlProvider>,
      ),
  },
  {
    // The pane of a wide host opens the card of the first row of the list (the owner checklist: the first
    // item is selected on the first open), so the fixture serves the cards of the rows beside the list.
    name: 'hr-employees',
    routes: [employeesRoute(CARDS), cardRoute, secondCardRoute, orgUnitRoute],
    render: () => page(<HrEmployeesPage />),
  },
  {
    // T-5427: the list inside the real frame with the side menu (a list screen is shot at 2133 px there).
    name: 'hr-employees-shell',
    routes: [employeesRoute(CARDS), cardRoute, secondCardRoute, orgUnitRoute],
    render: () => (
      <AuthContext.Provider value={AUTH}>
        <BrandingProvider>
          <AccessStateProvider state={ACCESS}>
            <LayoutPrefsProvider>
              <Suspense fallback={null}>
                <Routes>
                  <Route element={<AppShell fluid />}>
                    <Route path="*" element={<HrEmployeesPage />} />
                  </Route>
                </Routes>
              </Suspense>
            </LayoutPrefsProvider>
          </AccessStateProvider>
        </BrandingProvider>
      </AuthContext.Provider>
    ),
  },
  { name: 'hr-employees-empty', routes: [employeesRoute([]), orgUnitRoute], render: () => page(<HrEmployeesPage />) },
  {
    // A search that matched nobody: the list is empty and the search is applied, so the screen says that the
    // search found nothing (not that the company has no employees).
    name: 'hr-employees-no-match',
    routes: [employeesRoute([]), orgUnitRoute],
    render: () => page(<HrEmployeesPage initialSearch="NoSuchEmployee" />),
  },
  {
    // The long text: the list of a company whose card carries a long name. The cell of the name wraps inside
    // its column; nothing is cut and nothing overflows the table. The long card is the FIRST row of the list:
    // in the narrow window of the phone the second row lies below the fold, and the state would not be seen.
    name: 'hr-employees-long',
    routes: [employeesRoute([LONG_CARD, CARD]), longCardRoute, cardRoute, orgUnitRoute],
    render: () => page(<HrEmployeesPage />),
  },
  {
    name: 'hr-employees-create',
    routes: [employeesRoute(CARDS), cardRoute, secondCardRoute, orgUnitRoute, dictionaryRoute],
    render: () => page(<HrEmployeesPage newEmployee />),
  },
  {
    // The create form after a save that the server answered with the warning of the same full name (A-31).
    name: 'hr-employees-create-warning',
    routes: [employeesRoute(CARDS), cardRoute, secondCardRoute, orgUnitRoute],
    render: () => (
      <>
        {page(<HrEmployeesPage newEmployee />)}
        <HrIntlProvider>
          <ServerWarningToast />
        </HrIntlProvider>
      </>
    ),
  },
  {
    // The create form of a company whose lists of the units and of the positions are longer than the read of
    // the screen: the screen says that the lists are a part.
    name: 'hr-employees-create-limited',
    routes: [employeesRoute(CARDS), cardRoute, secondCardRoute, orgUnitPagedRoute],
    render: () => page(<HrEmployeesPage newEmployee />),
  },
  {
    name: 'hr-employee-card',
    initialPath: '/admin/hr/employees/card-1',
    routePattern: '/admin/hr/employees/:id',
    routes: [employeesRoute(ALL_CARDS), cardRoute, historyRoute, orgUnitRoute, dictionaryRoute],
    render: () => page(<HrEmployeesPage employeeId="card-1" />),
  },
  {
    // T-5085: the card in the change mode: the four fields of the sheet that the platform dictionaries serve
    // hold the CODE of the value (the picker shows the name of the code in the language of the screen) and the
    // old free-text value of the education (a code no dictionary holds: the field keeps it as it is and marks
    // it, so the officer replaces it).
    name: 'hr-employee-card-edit',
    initialPath: '/admin/hr/employees/card-1',
    routePattern: '/admin/hr/employees/:id',
    routes: [employeesRoute(ALL_CARDS), cardRoute, historyRoute, orgUnitRoute, dictionaryRoute],
    render: () =>
      page(
        <PressTestId testId="hr-employee-card-edit">
          <HrEmployeesPage employeeId="card-1" />
        </PressTestId>,
      ),
  },
  {
    name: 'hr-employee-card-history',
    initialPath: '/admin/hr/employees/card-1',
    routePattern: '/admin/hr/employees/:id',
    routes: [employeesRoute(ALL_CARDS), cardRoute, historyRoute, orgUnitRoute],
    render: () => page(<HrEmployeesPage employeeId="card-1" initialTab="history" />),
  },
  {
    // The long text: the card of an employee whose surname, name and address are long. The value of every
    // field wraps inside the sheet; nothing is cut.
    name: 'hr-employee-card-long',
    initialPath: '/admin/hr/employees/card-long',
    routePattern: '/admin/hr/employees/:id',
    routes: [employeesRoute(ALL_CARDS), longCardRoute, orgUnitRoute],
    render: () => page(<HrEmployeesPage employeeId="card-long" />),
  },
  {
    // The Leave tab of a dismissed card: the balance is shown, no correction is offered.
    name: 'hr-employee-card-dismissed-leave',
    initialPath: '/admin/hr/employees/card-dismissed',
    routePattern: '/admin/hr/employees/:id',
    routes: [
      employeesRoute(ALL_CARDS),
      dismissedCardRoute,
      orgUnitRoute,
      {
        // The read asks for the accrual lines of the months of service (REQ-954): the answer of the
        // route carries the sum, the movements, the day it is valid for, the earned days and the
        // accrual lines. A dismissed card keeps the register of its months of service.
        match: (path, method) => path === '/api/v1/modules/hr/employees/card-dismissed/leave-balance' && method === 'GET',
        reply: () => ({
          status: 200,
          body: {
            employee_card_id: 'card-dismissed',
            balance: '3.00',
            movements: [],
            as_of: '2026-12-27',
            earned: '4.50',
            recalculated_balance: '7.50',
            accrual: [
              { date: '2026-10-01', days: '1.50' },
              { date: '2026-11-01', days: '1.50' },
              { date: '2026-12-01', days: '1.50' },
            ],
          },
        }),
      },
    ],
    render: () => page(<HrEmployeesPage employeeId="card-dismissed" initialTab="leave" />),
  },
  {
    // A dismissed card is read-only: the screen says so and offers no change of the card.
    name: 'hr-employee-card-dismissed',
    initialPath: '/admin/hr/employees/card-dismissed',
    routePattern: '/admin/hr/employees/:id',
    routes: [employeesRoute(ALL_CARDS), dismissedCardRoute, orgUnitRoute],
    render: () => page(<HrEmployeesPage employeeId="card-dismissed" />),
  },
  {
    // T-4742: an archived card is read-only, names who archived it and why, and offers Restore.
    name: 'hr-employee-card-archived',
    initialPath: '/admin/hr/employees/card-archived',
    routePattern: '/admin/hr/employees/:id',
    routes: [employeesRoute(ALL_CARDS), archivedCardRoute, orgUnitRoute],
    render: () => page(<HrEmployeesPage employeeId="card-archived" />),
  },
  {
    // T-4742: the archive dialog open on a working card: the name and the personnel number of the card, the
    // reason the card is archived by and the two actions of the dialog.
    name: 'hr-employee-card-archive-dialog',
    initialPath: '/admin/hr/employees/card-1',
    routePattern: '/admin/hr/employees/:id',
    routes: [employeesRoute(ALL_CARDS), cardRoute, orgUnitRoute],
    render: () =>
      page(
        <PressTestId testId="hr-employee-card-archive">
          <HrEmployeesPage employeeId="card-1" />
        </PressTestId>,
      ),
  },
  {
    // T-4742: the archive write refused: the dialog stays open and names the refusal in its banner (the
    // design system, rule 3: the write error is a state of the screen).
    name: 'hr-employee-card-archive-refused',
    initialPath: '/admin/hr/employees/card-1',
    routePattern: '/admin/hr/employees/:id',
    routes: [employeesRoute(ALL_CARDS), cardRoute, orgUnitRoute, archiveRefusedRoute],
    render: () =>
      page(
        <ArchiveWriteRefused>
          <HrEmployeesPage employeeId="card-1" />
        </ArchiveWriteRefused>,
      ),
  },
  {
    // T-4742: the list with the "Show archived" switch on: the archived card is a row of the list and its
    // status pill says that it is archived. The archived card is the FIRST row, so that the pill is inside
    // the window of the shot (a shot cannot scroll the list).
    name: 'hr-employees-show-archived',
    routes: [employeesRoute([ARCHIVED_CARD, CARD]), archivedCardRoute, cardRoute, orgUnitRoute],
    render: () =>
      page(
        <PressTestId testId="hr-employees-show-archived">
          <HrEmployeesPage />
        </PressTestId>,
      ),
  },
  {
    // A working employee with a probation: the block of the probation on the card offers the mark of the
    // probation passed (B9, BP-HR-33).
    name: 'hr-employee-card-probation',
    initialPath: '/admin/hr/employees/card-probation',
    routePattern: '/admin/hr/employees/:id',
    routes: [employeesRoute(ALL_CARDS), probationCardRoute, historyRoute, orgUnitRoute],
    render: () => page(<HrEmployeesPage employeeId="card-probation" />),
  },
  {
    // The same employee after the mark: the block says the probation passed and offers no button.
    name: 'hr-employee-card-probation-passed',
    initialPath: '/admin/hr/employees/card-probation-passed',
    routePattern: '/admin/hr/employees/:id',
    routes: [employeesRoute(ALL_CARDS), probationPassedCardRoute, historyRoute, orgUnitRoute],
    render: () => page(<HrEmployeesPage employeeId="card-probation-passed" />),
  },
  {
    // REQ-971: the open list of the unit picker of the create form.
    name: 'hr-picker-unit',
    routes: [employeesRoute(CARDS), orgUnitRoute, dictionaryRoute],
    render: () => page(<OpenPicker name="hr-org-unit"><HrEmployeesPage newEmployee /></OpenPicker>),
  },
  {
    // REQ-971: a search that matched no unit.
    name: 'hr-picker-unit-nomatch',
    routes: [employeesRoute(CARDS), orgUnitRoute, dictionaryRoute],
    render: () => page(<OpenPicker name="hr-org-unit" term="zzz"><HrEmployeesPage newEmployee /></OpenPicker>),
  },
  {
    // REQ-971: a company with no unit yet: the line under the field.
    name: 'hr-picker-unit-empty',
    routes: [employeesRoute(CARDS), noOrgRoute, dictionaryRoute],
    render: () => page(<OpenPicker name="hr-org-unit"><HrEmployeesPage newEmployee /></OpenPicker>),
  },
]
