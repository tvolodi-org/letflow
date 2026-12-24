/** Harness fixtures of the core screens of T-5101 (the page type of the shell, platform design rule 16).
 *
 *  Three core screens of `web/src/pages` had no harness screen of their own, so a capture of them could not
 *  show them: `start-entry-page` (the page a "start a process" menu entry opens), `onboarding-progress-page`
 *  (the poll of the tenant onboarding) and `onboarding-result-page` (the outcome of a registration).
 *  The screens render the REAL pages; the data is invented. */
import { AuthContext, type AuthContextValue } from '@/auth/AuthContext'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import { accessState } from '@/auth/access/fixtures'
import OnboardingProgressPage from '@/pages/admin/onboarding/OnboardingProgressPage'
import OnboardingResultPage from '@/pages/admin/onboarding/OnboardingResultPage'
import StartEntryPage from '@/pages/start/StartEntryPage'
import type { UserSession } from '@/types/api'
import type { FixtureRoute, HarnessScreen } from '../types'

const AUTH = {
  session: { token: 'harness', tenant_id: 'harness-tenant' } as unknown as UserSession,
  isAuthenticated: true,
} as unknown as AuthContextValue

/** The one process the caller may start; the label is in the three languages of the catalogue. */
const STARTABLE = {
  items: [
    {
      name: 'visitor_registration',
      label: {
        en: 'Register a visitor',
        ru: 'Регистрация посетителя',
        kk: 'Келушіні тіркеу',
      },
      group: 'work',
      may_start: true,
    },
  ],
  truncated: false,
}

/** The onboarding record of the registration; the realm is not bound yet, so the page offers to bind it. */
const ONBOARDING = {
  id: 'obb-2026-0041',
  tenant_id: 'tenant-2026-0041',
  slug: 'known-co',
  hostname: 'known-co.example.test',
  created_at: '2026-12-23T09:00:00Z',
  login: {
    loginable: false,
    status: 'not_yet_loginable',
    idp_realm_id: null,
    next_steps: [
      'Create the realm in the identity provider.',
      'Bind the realm id on this page.',
    ],
  },
  administrator: {
    state: 'pending',
    grant_id: 'grant-2026-0041',
    message: 'The administrator becomes active at the first sign-in.',
    not_provisioned: [],
    next_steps: [],
  },
  ignored_fields: ['timezone'],
}

const startRoutes: FixtureRoute[] = [
  {
    match: (path, method) => path === '/api/v1/definitions/startable' && method === 'GET',
    reply: () => ({ status: 200, body: STARTABLE }),
  },
]

const onboardingRoutes: FixtureRoute[] = [
  {
    // The poll of the progress page: it never answers here, so the screen keeps its "in progress" state.
    match: (path, method) => path.startsWith('/api/v1/onboarding/') && method === 'GET',
    pending: true,
    reply: () => ({ status: 200, body: ONBOARDING }),
  },
  {
    // The record of the registration, read back by the query the result page sends.
    match: (path, method) => path === '/api/v1/onboarding' && method === 'GET',
    reply: () => ({ status: 200, body: ONBOARDING }),
  },
]

function inShell(page: React.ReactElement, state: 'tenant' | 'platform'): React.ReactElement {
  return (
    <AuthContext.Provider value={AUTH}>
      <AccessStateProvider state={accessState(state === 'platform' ? 'platformAdmin' : 'tenantAdmin')}>
        <div className="lf-main">
          <main className="lf-content">{page}</main>
        </div>
      </AccessStateProvider>
    </AuthContext.Provider>
  )
}

export const corePageTypeScreens: HarnessScreen[] = [
  {
    name: 'start-entry-page',
    initialPath: '/start/visitor_registration',
    routePattern: '/start/:name',
    routes: startRoutes,
    render: () => inShell(<StartEntryPage />, 'tenant'),
  },
  {
    name: 'onboarding-progress-page',
    initialPath: '/admin/onboarding/obb-2026-0041/progress',
    routePattern: '/admin/onboarding/:onboardingId/progress',
    routes: onboardingRoutes,
    render: () => inShell(<OnboardingProgressPage />, 'platform'),
  },
  {
    name: 'onboarding-result-page',
    // The query of the hostname is the one the page reads to restore the record after a reload.
    initialPath: '/admin/onboarding/obb-2026-0041/result?hostname=known-co.example.test',
    routePattern: '/admin/onboarding/:onboardingId/result',
    routes: onboardingRoutes,
    render: () => inShell(<OnboardingResultPage />, 'platform'),
  },
]
