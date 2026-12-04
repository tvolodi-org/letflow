/** Harness fixture for the Notification templates admin screen (BP-TENANT-ADMIN-26, TA-B9 part 1). */
import { AuthContext, type AuthContextValue } from '@/auth/AuthContext'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import type { AccessState } from '@/auth/access/types'
import NotificationTemplatesPage from '@/pages/admin/NotificationTemplatesPage'
import type { UserSession } from '@/types/api'
import type { FixtureRoute, HarnessScreen } from '../types'

const AUTH = {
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
  info: { roles: [], platform_tenant: false, permissions: ['NotificationTemplatesManage', 'MyAccessRead'] },
}

const BASE = '/api/v1/notification-templates'

const routes: FixtureRoute[] = [
  {
    match: (path, method) => path === `${BASE}/catalogue` && method === 'GET',
    reply: (state) =>
      state === 'error'
        ? { status: 500, body: { title: 'Fixture error', status: 500 } }
        : {
            status: 200,
            body: {
              items: state === 'empty' ? [] : [
                { template_key: 'task_assigned', placeholders: ['task_name', 'tenant_name'] },
                { template_key: 'exam_result', placeholders: ['exam_title'] },
              ],
            },
          },
  },
  {
    match: (path, method) => path === BASE && method === 'GET',
    reply: () => ({
      status: 200,
      body: {
        templates: [
          { template_key: 'task_assigned', locale: 'en', subject: 'New task: {task_name}', body: 'Hello, {task_name} is waiting.', updated_at: '2026-12-01T00:00:00Z' },
        ],
      },
    }),
  },
]

export const notificationTemplatesScreens: HarnessScreen[] = [
  {
    name: 'notification-templates',
    routes,
    render: () => (
      <AuthContext.Provider value={AUTH}>
        <AccessStateProvider state={ACCESS}>
          <NotificationTemplatesPage />
        </AccessStateProvider>
      </AuthContext.Provider>
    ),
  },
]
