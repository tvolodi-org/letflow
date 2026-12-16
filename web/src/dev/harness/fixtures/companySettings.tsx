/** Harness fixtures of the "Company name and time zone" section (task T-2403) and of the
 *  "Conclusion warnings" card (task T-4605). Invented data only. */
import type { ReactElement } from 'react'
import { AuthContext, type AuthContextValue } from '@/auth/AuthContext'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import { CompanyNameTimezone } from '@/pages/admin/CompanyNameTimezone'
import { ConclusionWarnings } from '@/pages/admin/ConclusionWarnings'
import type { UserSession } from '@/types/api'
import type { FixtureRoute, HarnessScreen } from '../types'

const routes: FixtureRoute[] = [
  {
    match: (path, method) => path === '/api/v1/tenant/settings' && method === 'GET',
    reply: () => ({
      status: 200,
      body: {
        tenant_id: 'harness-tenant',
        app_name: 'Steppe Supply LLP',
        timezone: 'Asia/Almaty',
        'stock.conclusion_warning_days': 30,
        'stock.conclusion_warning_user_ids': [],
      },
    }),
  },
  {
    match: (path, method) => path === '/api/v1/identity/users' && method === 'GET',
    reply: () => ({
      status: 200,
      body: {
        items: [
          {
            id: '11111111-1111-4111-8111-111111111111',
            username: 'a.sultanova',
            display_name: 'Aigul Sultanova',
            email: 'a.sultanova@example.test',
          },
          {
            id: '22222222-2222-4222-8222-222222222222',
            username: 'd.ivanov',
            display_name: 'Dmitry Ivanov',
            email: 'd.ivanov@example.test',
          },
        ],
        next_cursor: null,
        count: 2,
      },
    }),
  },
]

const AUTH = { session: { token: 'harness', tenant_id: 'harness-tenant' } as unknown as UserSession, isAuthenticated: true } as unknown as AuthContextValue
const ACCESS = { status: 'ready' as const, info: { roles: [], platform_tenant: false, permissions: ['TenantSettingsManage'] } }

function withAuth(page: ReactElement): ReactElement {
  return (
    <AuthContext.Provider value={AUTH}>
      <AccessStateProvider state={ACCESS}>
        <div className="lf-main">
          <main className="lf-content">{page}</main>
        </div>
      </AccessStateProvider>
    </AuthContext.Provider>
  )
}

export const companySettingsScreens: HarnessScreen[] = [
  { name: 'company-name-timezone', routes, render: () => withAuth(<CompanyNameTimezone />) },
  { name: 'conclusion-warnings', routes, render: () => withAuth(<ConclusionWarnings />) },
]
