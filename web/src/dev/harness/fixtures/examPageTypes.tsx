/** Harness fixtures of the exam screens that declare a page type (T-5102, platform design rule 16).
 *
 *  Three exam screens of `web/src/modules/exam` had no harness screen of their own, so a capture of
 *  them could not show them: the question editor (`admin/questions/new`), the exam session
 *  (`exam/:examId/session`) and the grading of one answer (`exam/grading/:sessionId/:questionId`).
 *  The screens render the REAL pages; the data is invented. */
import { AuthContext, type AuthContextValue } from '@/auth/AuthContext'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import { accessState } from '@/auth/access/fixtures'
import ExamGradingAnswerPage from '@/modules/exam/ExamGradingAnswerPage'
import ExamSessionPage from '@/modules/exam/ExamSessionPage'
import QuestionEditorPage from '@/modules/exam/QuestionEditorPage'
import type { UserSession } from '@/types/api'
import type { FixtureRoute, HarnessScreen } from '../types'

const AUTH = {
  session: { token: 'harness', tenant_id: 'harness-tenant' } as unknown as UserSession,
  isAuthenticated: true,
} as unknown as AuthContextValue

/** The categories of the question editor: the query of the editor reads them through the generic
 *  entity query, so the fixture answers that one route with a page of records. */
const CATEGORY = {
  record_id: 'cat-1',
  field_values: { name: { en: 'Warehouse operations', ru: 'Складские операции', kk: 'Қойма операциялары' } },
  deleted: false,
  entity_def_version: '1',
  last_event_global_seq: 1,
}

/** The session of the exam: one question of the single-choice type and its saved answer. */
const SESSION = {
  session: {
    id: 'sess-001',
    exam_id: 'exam-001',
    candidate_id: 'cand-001',
    status: 'in_progress',
    seed: 7,
    started_at: '2026-12-24T08:00:00Z',
    expires_at: '2026-12-24T09:00:00Z',
    score_pct: null,
    passed: null,
  },
  remaining_seconds: 1_800,
  questions: [
    {
      question_id: 'q-1',
      sort_order: 1,
      type: 'single',
      stem: { en: 'Which document carries the counted quantity?', ru: 'Какой документ несёт количество?', kk: 'Қай құжат мөлшерді жүктереді?' },
      options: [
        { id: 'o-1', text: { en: 'Quick count', ru: 'Инвентаризация', kk: 'Инвентаризациялау' } },
        { id: 'o-2', text: { en: 'Stock movement', ru: 'Движение запасов', kk: 'Қор қозғалысы' } },
      ],
    },
  ],
  answers: {
    'q-1': { selected_option_ids: [], text_answer: null, time_spent_seconds: 0, saved_at: null },
  },
}

/** The answer of the grading screen: the short text of one candidate, with the maximum score. */
const ANSWER = {
  session_id: 'sess-001',
  question_id: 'q-1',
  exam_title: 'Warehouse operations, level 2',
  stem: 'Which document carries the counted quantity?',
  max_score: 5,
  submitted_at: '2026-12-24T08:42:00Z',
  text_answer: 'The quick count document of the stock module.',
}

const editorRoutes: FixtureRoute[] = [
  {
    match: (path, method) => path === '/api/v1/entities/query' && method === 'POST',
    reply: () => ({ status: 200, body: { items: [CATEGORY], next_cursor: null } }),
  },
]

const sessionRoutes: FixtureRoute[] = [
  {
    match: (path, method) => path === '/api/v1/modules/exam/exam-sessions' && method === 'POST',
    reply: () => ({ status: 201, body: SESSION }),
  },
]

const gradingRoutes: FixtureRoute[] = [
  {
    match: (path, method) =>
      path === '/api/v1/modules/exam/grading-queue/sess-001/q-1' && method === 'GET',
    reply: () => ({ status: 200, body: ANSWER }),
  },
]

function inShell(page: React.ReactElement): React.ReactElement {
  return (
    <AuthContext.Provider value={AUTH}>
      <AccessStateProvider state={accessState('tenantAdmin')}>
        <div className="lf-main">
          <main className="lf-content">{page}</main>
        </div>
      </AccessStateProvider>
    </AuthContext.Provider>
  )
}

export const examPageTypeScreens: HarnessScreen[] = [
  {
    name: 'exam-question-editor',
    initialPath: '/admin/questions/new',
    routePattern: 'admin/questions/new',
    routes: editorRoutes,
    render: () => inShell(<QuestionEditorPage />),
  },
  {
    name: 'exam-session',
    initialPath: '/exam/exam-001/session',
    routePattern: 'exam/:examId/session',
    routes: sessionRoutes,
    render: () => inShell(<ExamSessionPage />),
  },
  {
    name: 'exam-grading-answer',
    initialPath: '/exam/grading/sess-001/q-1',
    routePattern: 'exam/grading/:sessionId/:questionId',
    routes: gradingRoutes,
    render: () => inShell(<ExamGradingAnswerPage />),
  },
]
