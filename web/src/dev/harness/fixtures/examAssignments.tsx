/** Harness fixtures of E2 (T-3789): the assign-exam section of the exam builder. Invented data only.
 *  `exam-assign` lists two assignments; `exam-assign-search` types a name and picks a candidate;
 *  states empty / loading / error come from the harness state buttons. */
import { useEffect } from 'react'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { AuthContext, type AuthContextValue } from '@/auth/AuthContext'
import { ExamIntlProvider } from '@/modules/exam/ExamIntlProvider'
import { ExamAssignmentsPanel } from '@/modules/exam/ExamAssignmentsPanel'
import ExamListPage from '@/modules/exam/ExamListPage'
import ExamMyResultsPage from '@/modules/exam/ExamMyResultsPage'
import type { ReactNode } from 'react'
import { holdHarnessReady } from '../fixtureFetch'
import type { FixtureRoute, HarnessScreen } from '../types'

const EXAM = '11111111-1111-4111-8111-111111111111'
const USERS = [
  { id: 'u1', display_name: 'Aigerim Sadykova', email: 'aigerim@example.test', status: 'active' },
  { id: 'u2', display_name: 'Dauren Omarov', email: 'dauren@example.test', status: 'active' },
]
const AUTH = { session: { tenant_id: 'harness-tenant' }, isAuthenticated: true } as unknown as AuthContextValue

const routes: FixtureRoute[] = [
  {
    match: (path, method) => method === 'GET' && path === '/api/v1/modules/exam/assignments',
    reply: (state) => ({
      status: 200,
      body: {
        truncated: false,
        items:
          state === 'empty'
            ? []
            : [
                { record_id: 'a1', field_values: { exam_id: EXAM, assignee_type: 'user', assignee_id: 'u1', deadline: '2026-12-20T18:00:00+05:00', active: true } },
                { record_id: 'a2', field_values: { exam_id: EXAM, assignee_type: 'all', active: true } },
              ],
      },
    }),
  },
  {
    match: (path, method) => method === 'GET' && /^\/api\/v1\/identity\/users\/[^/]+$/.test(path),
    reply: (_s, path) => ({ status: 200, body: USERS.find((u) => path.endsWith(`/${u.id}`)) ?? USERS[0] }),
  },
  {
    match: (path, method) => method === 'GET' && path === '/api/v1/identity/users',
    reply: () => ({ status: 200, body: { items: USERS, next_cursor: null } }),
  },
]

/** Types the search term through the real input so the candidate list renders. */
function Driver() {
  useEffect(() => {
    const release = holdHarnessReady()
    let tries = 0
    const timer = window.setInterval(() => {
      tries += 1
      const el = document.querySelector<HTMLInputElement>('[data-testid="exam-assign-search"]')
      if (el) {
        Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value')?.set?.call(el, 'ai')
        el.dispatchEvent(new Event('input', { bubbles: true }))
      }
      const pick = document.querySelector<HTMLInputElement>('[data-testid="exam-assign-candidate-u1"]')
      if (pick) {
        pick.click()
        window.clearInterval(timer)
        window.setTimeout(release, 300)
      } else if (tries > 100) {
        window.clearInterval(timer)
        release()
      }
    }, 50)
    return () => {
      window.clearInterval(timer)
      release()
    }
  }, [])
  return null
}

function screen(name: string, withDriver: boolean): HarnessScreen {
  return {
    name,
    routes,
    render: () => {
      const qc = new QueryClient({ defaultOptions: { queries: { retry: false } } })
      return (
        <AuthContext.Provider value={AUTH}>
          <QueryClientProvider client={qc}>
            <ExamIntlProvider>
              <main className="lf-content">
                <ExamAssignmentsPanel examId={EXAM} />
              </main>
              {withDriver && <Driver />}
            </ExamIntlProvider>
          </QueryClientProvider>
        </AuthContext.Provider>
      )
    },
  }
}

/** T-4676: the two exam pages that read with the module's own query keys, so a capture shows them loading through those keys. */
function pageScreen(name: string, path: string, body: unknown, page: ReactNode): HarnessScreen {
  return {
    name,
    routes: [{ match: (p, method) => method === 'GET' && p.split('?')[0] === path, reply: () => ({ status: 200, body }) }],
    render: () => (
      <AuthContext.Provider value={AUTH}>
        <QueryClientProvider client={new QueryClient({ defaultOptions: { queries: { retry: false } } })}>
            <main className="lf-content">{page}</main>
        </QueryClientProvider>
      </AuthContext.Provider>
    ),
  }
}

export const examAssignmentsScreens: HarnessScreen[] = [
  screen('exam-assign', false),
  screen('exam-assign-pick', true),
  pageScreen(
    'exam-list-keys',
    '/api/v1/modules/exam/exam-sessions/available',
    { items: [{ record_id: EXAM, field_values: { title: { en: 'Fire safety', ru: 'Пожарная безопасность', kk: 'Өрт қауіпсіздігі' } } }], next_cursor: null },
    <ExamListPage />,
  ),
  pageScreen('exam-my-results-keys', '/api/v1/modules/exam/exam-sessions/mine', { items: [], next_cursor: null }, <ExamMyResultsPage />),
]
