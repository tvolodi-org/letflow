/** Harness fixtures of the Time codes settings screen (HR slice 5, row B3; BP-PLATFORM-51/52): the table of
 *  the kinds of time, the empty table, the editing of one row, the refusal of the save, the save that fails
 *  without naming a field, the read that is refused, the loading state and the load error. Invented codes
 *  only (D-261). Own file (one registry line). */
import type { ReactElement } from 'react'
import { AuthContext, type AuthContextValue } from '@/auth/AuthContext'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import { RequirePermission } from '@/auth/access'
import TimeCodesPage, { type TimeCodesPageProps } from '@/pages/admin/time-codes/TimeCodesPage'
import type { TimeCodeItem } from '@/api/timeCodes'
import type { UserSession } from '@/types/api'
import type { FixtureRoute, HarnessLang, HarnessScreen } from '../types'

/** The sixteen system kinds of time (D-268) with the codes of the country default and one row of the company. */
const item = (kind: string, code: string | null, legend: string | null, worked: boolean, totals: boolean, source: 'default' | 'tenant'): TimeCodeItem => ({
  kind,
  code,
  legend,
  counts_as_worked: worked,
  in_totals: totals,
  source,
})

const ITEMS: TimeCodeItem[] = [
  item('worked_day', 'hours', 'Число — отработанные часы', true, true, 'default'),
  item('shortened_day', 'hours', null, true, true, 'default'),
  item('night_work', null, null, true, false, 'default'),
  item('overtime', null, null, true, false, 'default'),
  item('holiday_work', null, null, true, false, 'default'),
  item('day_off', 'В', 'Выходной день', false, false, 'default'),
  item('public_holiday', 'П', 'Праздничный день', false, false, 'default'),
  item('annual_leave', 'О', 'Ежегодный оплачиваемый отпуск', false, true, 'default'),
  item('additional_leave', null, null, false, false, 'default'),
  item('unpaid_leave', 'ОЗ', 'Отпуск без сохранения заработной платы', false, false, 'default'),
  item('study_leave', null, null, false, false, 'default'),
  item('maternity_childcare_leave', null, null, false, false, 'default'),
  item('sick_leave', 'Б', 'Больничный (временная нетрудоспособность)', false, true, 'default'),
  item('business_trip', 'К', 'Командировка', false, true, 'default'),
  item('downtime', null, null, false, false, 'default'),
  item('absence', 'Н', 'Неявка без уважительной причины', false, true, 'default'),
]

const AUTH = {
  session: { token: 'harness', tenant_id: 'harness-tenant' } as unknown as UserSession,
  isAuthenticated: true,
} as unknown as AuthContextValue
const ACCESS = {
  status: 'ready' as const,
  info: { roles: [], platform_tenant: false, permissions: ['TimeCodesManage'] },
}

const listRoute = (items: TimeCodeItem[]): FixtureRoute => ({
  match: (path, method) => path === '/api/v1/time-codes' && method === 'GET',
  reply: () => ({ status: 200, body: { items } }),
})
/** The read is refused: the screen shows the not-allowed state (a user without the permission). */
const forbiddenRoute: FixtureRoute = {
  match: (path, method) => path === '/api/v1/time-codes' && method === 'GET',
  reply: () => ({ status: 403, body: { type: 'about:blank', title: 'Forbidden', status: 403 } }),
}
const putRoute = (status: number, body: unknown): FixtureRoute => ({
  match: (path, method) => path.startsWith('/api/v1/time-codes/') && method === 'PUT',
  reply: () => ({ status, body }),
})

const page = (lang: HarnessLang, props: TimeCodesPageProps = {}): ReactElement => (
  <AuthContext.Provider value={AUTH}>
    <AccessStateProvider state={ACCESS}>
      <div className="lf-main">
        <main className="lf-content">
          <RequirePermission permission="TimeCodesManage">
            <TimeCodesPage locale={lang} {...props} />
          </RequirePermission>
        </main>
      </div>
    </AccessStateProvider>
  </AuthContext.Provider>
)

/* The same table with the code of the row the scenario writes (`worked_day` = `Z9`). The first row is the
   one that is edited, so the state shows in the capture without scrolling. */
const EDITED: TimeCodeItem[] = ITEMS.map((row) =>
  row.kind === 'worked_day' ? { ...row, code: 'Z9', legend: 'Число — отработанные часы' } : row,
)

const listRoutes: FixtureRoute[] = [listRoute(ITEMS)]
const editRoutes: FixtureRoute[] = [listRoute(EDITED)]
const refusedBody = {
  type: 'about:blank',
  title: 'Unprocessable Entity',
  status: 422,
  detail: 'time_code_taken',
  field: 'code',
  other_kind: 'day_off',
}

export const timeCodesScreens: HarnessScreen[] = [
  { name: 'time-codes', routes: listRoutes, render: ({ lang }) => page(lang) },
  { name: 'time-codes-empty', routes: [listRoute([])], render: ({ lang }) => page(lang) },
  { name: 'time-codes-loading', routes: listRoutes, render: ({ lang }) => page(lang) },
  { name: 'time-codes-error', routes: listRoutes, render: ({ lang }) => page(lang) },
  {
    name: 'time-codes-edit',
    routes: editRoutes,
    render: ({ lang }) => page(lang, { initialEditKind: 'worked_day' }),
  },
  {
    name: 'time-codes-refused',
    routes: [...editRoutes, putRoute(422, refusedBody)],
    render: ({ lang }) => page(lang, { initialEditKind: 'worked_day', submitOnMount: true }),
  },
  {
    name: 'time-codes-saveerror',
    routes: [...editRoutes, putRoute(500, { type: 'about:blank', title: 'Fixture error', status: 500 })],
    render: ({ lang }) => page(lang, { initialEditKind: 'worked_day', submitOnMount: true }),
  },
  {
    name: 'time-codes-forbidden',
    routes: [forbiddenRoute],
    render: ({ lang }) => page(lang),
  },
]
