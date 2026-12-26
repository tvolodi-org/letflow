/** Harness fixtures of the "Company name and time zone" section (task T-2403) and of the
 *  "Conclusion warnings" card (task T-4605). Invented data only. */
import type { ReactElement } from 'react'
import { AuthContext, type AuthContextValue } from '@/auth/AuthContext'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import AppearanceSettingsPage from '@/pages/admin/AppearanceSettingsPage'
import { CompanyNameTimezone } from '@/pages/admin/CompanyNameTimezone'
import { ConclusionWarnings } from '@/pages/admin/ConclusionWarnings'
import { ModuleSettings } from '@/pages/admin/ModuleSettings'
import type { UserSession } from '@/types/api'
import type { FixtureRoute, HarnessScreen } from '../types'

// The two users of the company. Aigul is on the first page of the list, Dmitry is on the next
// one — and Dmitry is the user the company chose to warn, so the card has to name him by his own
// record and never by his id (T-4605, owner checklist item 5).
const USER_A = {
  id: '11111111-1111-4111-8111-111111111111',
  username: 'a.sultanova',
  display_name: 'Aigul Sultanova',
  email: 'a.sultanova@example.test',
  status: 'active',
}
const USER_B = {
  id: '22222222-2222-4222-8222-222222222222',
  username: 'd.ivanov',
  display_name: 'Dmitry Ivanov',
  email: 'd.ivanov@example.test',
  status: 'active',
}
const USERS = [USER_A, USER_B]

const routes: FixtureRoute[] = [
  {
    match: (path, method) => path === '/api/v1/tenant/settings' && method === 'GET',
    reply: state => ({
      status: 200,
      body: {
        tenant_id: 'harness-tenant',
        app_name: 'Steppe Supply LLP',
        timezone: 'Asia/Almaty',
        country: 'KZ',
        'stock.conclusion_warning_days': 30,
        // The company warns Dmitry. He is not on the first page of the list, so the card reads
        // his own record to name him. The `empty` state of the harness has nobody to warn.
        'stock.conclusion_warning_user_ids': state === 'empty' ? [] : [USER_B.id],
        // T-4820: the module settings that moved here; the `empty` state has none set.
        'assets.count_signer_role': state === 'empty' ? null : 'chief_accountant',
        'assets.count_freeze_limit_minutes': state === 'empty' ? null : 90,
        'assets.expiry_lead_days': state === 'empty' ? null : 30,
        'hr.unlinked_kinds': state === 'empty' ? null : ['bonus', 'leave'],
      },
    }),
  },
  {
    // The preferences of the caller: the "document layout" card of the company settings page
    // reads the tenant default of the layout from here.
    match: (path, method) => path === '/api/v1/me/preferences' && method === 'GET',
    reply: () => ({
      status: 200,
      body: {
        preferences: {},
        effective: {},
        tenant_defaults: { 'ui.document_layout_default': 'row' },
      },
    }),
  },
  {
    match: (path, method) => path === '/api/v1/identity/users' && method === 'GET',
    // The `empty` state of the harness answers no user at all: the card then shows its
    // own "nobody to choose" state (T-4605). The other states answer the first page only.
    reply: state => ({
      status: 200,
      body: {
        items: state === 'empty' ? [] : [USER_A],
        next_cursor: null,
        count: state === 'empty' ? 0 : 1,
      },
    }),
  },
  {
    // The record of one user: how the card names a chosen user that the list does not show.
    match: (path, method) => method === 'GET' && path.startsWith('/api/v1/identity/users/'),
    reply: (_state, path) => {
      const id = path.slice('/api/v1/identity/users/'.length)
      const user = USERS.find(u => u.id === id)

      return user
        ? { status: 200, body: user }
        : { status: 404, body: { title: 'No such user', status: 404 } }
    },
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
  { name: 'module-settings', routes, render: () => withAuth(<ModuleSettings />) },
  // The company settings page itself: the card of the "Conclusion warnings" section in the
  // place the page shows it (the third card of the page).
  { name: 'appearance-settings', routes, render: () => withAuth(<AppearanceSettingsPage />) },
]
