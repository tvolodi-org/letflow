/** Harness fixture of the exam builder (T-5115): the availability window is typed in the shared date-time field.
 *  The screen renders the REAL page; the exam is invented and carries a window, so the fields show a value. */
import { AuthContext, type AuthContextValue } from '@/auth/AuthContext'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import { accessState } from '@/auth/access/fixtures'
import ExamBuilderPage from '@/modules/exam/ExamBuilderPage'
import type { UserSession } from '@/types/api'
import type { FixtureRoute, HarnessScreen } from '../types'

const AUTH = {
  session: { token: 'harness', tenant_id: 'harness-tenant' } as unknown as UserSession,
  isAuthenticated: true,
} as unknown as AuthContextValue

const EXAM_ID = '11111111-1111-4111-8111-111111111111'

const EXAM = {
  record_id: EXAM_ID,
  field_values: {
    title: { en: 'Warehouse operations, level 2', ru: 'Складские операции, уровень 2', kk: 'Қойма операциялары, 2-деңгей' },
    status: 'draft',
    time_limit_minutes: 60,
    passing_score_pct: 70,
    max_attempts: 2,
    available_from: '2026-12-30T04:30:00Z',
    available_until: '2027-01-15T13:00:00Z',
    shuffle_questions: false,
    shuffle_options: false,
    show_answers: 'never',
    on_tab_switch: 'log',
    certificate_enabled: false,
  },
  deleted: false,
  entity_def_version: '1',
  last_event_global_seq: 1,
}

const routes: FixtureRoute[] = [
  {
    match: (path, method) => path === '/api/v1/modules/exam/assignments' && method === 'GET',
    reply: () => ({ status: 200, body: { items: [], truncated: false } }),
  },
  {
    match: (path, method) => path === '/api/v1/entities/query' && method === 'POST',
    reply: (_state, _path, body) => {
      const type = (body as { entity_type?: string } | undefined)?.entity_type
      return { status: 200, body: { items: type === 'exam' ? [EXAM] : [], next_cursor: null } }
    },
  },
]

export const examBuilderScreens: HarnessScreen[] = [
  {
    name: 'exam-builder-window',
    initialPath: `/admin/bilimbaga/exam-builder/${EXAM_ID}`,
    routePattern: 'admin/bilimbaga/exam-builder/:examId',
    routes,
    render: () => (
      <AuthContext.Provider value={AUTH}>
        <AccessStateProvider state={accessState('tenantAdmin')}>
          <div className="lf-main">
            <main className="lf-content">
              <ExamBuilderPage />
            </main>
          </div>
        </AccessStateProvider>
      </AuthContext.Provider>
    ),
  },
]
