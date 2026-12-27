/** Harness fixtures of T-5202: the platform operator's Services list and the onboarding Progress and Result
 *  screens (the Register screen has its own fixture, registerTenantPage). Dev only, invented data.
 *  Progress polls a request that never answers; Result is restored through the hostname lookup. */
import { AuthContext, type AuthContextValue } from '@/auth/AuthContext'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import { accessState } from '@/auth/access/fixtures'
import ServicesPage from '@/pages/admin/services/ServicesPage'
import OnboardingProgressPage from '@/pages/admin/onboarding/OnboardingProgressPage'
import OnboardingResultPage from '@/pages/admin/onboarding/OnboardingResultPage'
import { useEffect } from 'react'
import type { UserSession } from '@/types/api'
import type { HarnessScreen } from '../types'

const AUTH = {
  session: { token: 'harness', display_name: 'Operator' } as unknown as UserSession,
} as unknown as AuthContextValue

const service = (id: string, over: Record<string, unknown> = {}) => ({
  service_id: id, endpoint_url: `https://${id}.example.test/run`, request_schema: '{}', response_schema: '{}',
  required_auth: 'none', timeout_ms: 5000, max_retries: 1, scope: 'global', owner_tenant_id: null,
  created_at: '2026-11-01T09:00:00Z', updated_at: '2026-11-01T09:00:00Z', version: '1.0.0', status: 'ACTIVE', ...over,
})

const RECORD = {
  id: 'ob-1', tenant_id: 't-1', slug: 'steppe-foods', hostname: 'steppe.example.test', created_at: '2026-12-01T09:00:00Z',
  login: { loginable: false, status: 'not_yet_loginable', idp_realm_id: null, next_steps: [] },
  administrator: { state: 'none', message: '', not_provisioned: [], next_steps: [] },
}

const wrap = (el: React.ReactElement) => (
  <AuthContext.Provider value={AUTH}>
    <AccessStateProvider state={accessState('platformAdmin')}>{el}</AccessStateProvider>
  </AuthContext.Provider>
)

/** Clicks the nth button of the screen once the service rows have rendered, so a dialog is open for the capture.
 *  Index 0 is Register; 1..4 are Edit scope, Publish, Retire, Delete of the first row (language independent). */
function OpenDialog({ index }: { index: number }) {
  useEffect(() => {
    let tries = 0
    const timer = window.setInterval(() => {
      const buttons = Array.from(document.querySelectorAll('button'))
      tries += 1
      if (buttons.length > 4 || tries > 100) {
        window.clearInterval(timer)
        buttons[index]?.click()
      }
    }, 50)
    return () => window.clearInterval(timer)
  }, [index])
  return <ServicesPage />
}

const servicesRoutes = [
  {
    match: (p: string, m: string) => m === 'GET' && p === '/api/v1/admin/services',
    reply: () => ({
      status: 200,
      body: { items: [service('geocoder'), service('mailer', { scope: 'tenant', owner_tenant_id: 'steppe-foods', required_auth: 'oauth2' })], next_cursor: null },
    }),
  },
]

const dialogScreen = (name: string, index: number): HarnessScreen => ({
  name,
  initialPath: '/admin/services',
  routePattern: '/admin/services',
  routes: servicesRoutes,
  render: () => wrap(<OpenDialog index={index} />),
})

export const platformOperatorScreens: HarnessScreen[] = [
  {
    name: 'platform-services',
    initialPath: '/admin/services',
    routePattern: '/admin/services',
    routes: [
      {
        match: (p, m) => m === 'GET' && p === '/api/v1/admin/services',
        reply: () => ({
          status: 200,
          body: { items: [service('geocoder'), service('mailer', { scope: 'tenant', owner_tenant_id: 'steppe-foods', required_auth: 'oauth2' })], next_cursor: null },
        }),
      },
    ],
    render: () => wrap(<ServicesPage />),
  },
  {
    name: 'platform-onboarding-progress',
    initialPath: '/admin/onboarding/ob-1/progress',
    routePattern: '/admin/onboarding/:onboardingId/progress',
    routes: [{ match: (p) => p.startsWith('/api/v1/onboarding'), pending: true, reply: () => ({ status: 200, body: {} }) }],
    render: () => wrap(<OnboardingProgressPage />),
  },
  {
    name: 'platform-onboarding-result',
    initialPath: '/admin/onboarding/ob-1/result?hostname=steppe.example.test',
    routePattern: '/admin/onboarding/:onboardingId/result',
    routes: [{ match: (p, m) => m === 'GET' && p === '/api/v1/onboarding', reply: () => ({ status: 200, body: RECORD }) }],
    render: () => wrap(<OnboardingResultPage />),
  },
  {
    name: 'platform-onboarding-restore-failed',
    initialPath: '/admin/onboarding/ob-1/result',
    routePattern: '/admin/onboarding/:onboardingId/result',
    routes: [],
    render: () => wrap(<OnboardingResultPage />),
  },
  dialogScreen('platform-services-register', 0),
  dialogScreen('platform-services-edit-scope', 1),
  dialogScreen('platform-services-publish', 2),
  dialogScreen('platform-services-retire', 3),
  dialogScreen('platform-services-delete', 4),
]
