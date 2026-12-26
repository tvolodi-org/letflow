/** Harness fixtures of T-5196: the select placeholder of the form field factory and the three
 *  help components (trigger, panel, staleness badge), so each can be captured in en, ru and kk.
 *  Screens: field-factory-select, help-trigger-badges, help-panel-stale, help-panel-reviewed.
 *  Invented data. The words come from the UI-language store the harness sets.
 */
import type { ReactElement } from 'react'
import { useForm, type FieldValues } from 'react-hook-form'
import { renderFormField } from '@/components/forms/FieldFactory'
import { HelpTrigger } from '@/components/help/HelpTrigger'
import { HelpPanel } from '@/components/help/HelpPanel'
import { StalenessBadge } from '@/components/help/StalenessBadge'
import type { ResolvedHelpContent } from '@/types/help'
import type { TaskFormField } from '@/types/forms'
import { AuthContext, type AuthContextValue } from '@/auth/AuthContext'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import type { UserSession } from '@/types/api'
import type { FixtureRoute, HarnessScreen } from '../types'

const SELECT_FIELD: TaskFormField = { name: 'priority', required: false, type: 'select', title: 'Priority', enum: ['low', 'normal', 'high'] }

function SelectForm(): ReactElement {
  const { register, control } = useForm<FieldValues>()
  return <>{renderFormField('priority', SELECT_FIELD, undefined, undefined, register('priority'), undefined, control)}</>
}

const CONTENT: ResolvedHelpContent = {
  id: 'help-t5196',
  screenId: 'harness-help',
  processDefinitionId: null,
  title: 'Purchase requests',
  body: 'Fill in the request and send it for approval.',
  status: 'live',
  confirmedAt: '2026-12-01T00:00:00Z',
  confirmedForDefinitionVersion: null,
  media: [],
  scope: 'tenant',
  stale: false,
}

const routes: FixtureRoute[] = [
  {
    match: (p, m) => p === '/api/v1/help/resolved' && m === 'GET',
    reply: () => ({
      status: 200,
      body: {
        id: CONTENT.id,
        screen_id: CONTENT.screenId,
        process_definition_id: null,
        title: CONTENT.title,
        body: CONTENT.body,
        status: 'live',
        confirmed_at: CONTENT.confirmedAt,
        confirmed_for_definition_version: null,
        media: [],
        scope: 'tenant',
        stale: true,
      },
    }),
  },
]

const AUTH = {
  session: { token: 'h.e30.s', tenant_id: 'harness-tenant' } as unknown as UserSession,
  isAuthenticated: true,
} as unknown as AuthContextValue

const ACCESS = {
  status: 'ready' as const,
  info: { roles: [], platform_tenant: false, user_id: 'u-harness', permissions: [] },
}

function Shell({ children }: { children: ReactElement }): ReactElement {
  return (
    <AuthContext.Provider value={AUTH}>
      <AccessStateProvider state={ACCESS}>
        <div className="lf-main">
          <main className="lf-content">{children}</main>
        </div>
      </AccessStateProvider>
    </AuthContext.Provider>
  )
}

export const helpComponentScreens: HarnessScreen[] = [
  {
    name: 'field-factory-select',
    routes: [],
    render: () => (
      <Shell>
        <SelectForm />
      </Shell>
    ),
  },
  {
    name: 'help-trigger-badges',
    routes,
    render: () => (
      <Shell>
        <div style={{ display: 'flex', flexDirection: 'column', gap: 'var(--space-3)' }}>
          <HelpTrigger screenId="harness-help" />
          <StalenessBadge kind="stale" />
          <StalenessBadge kind="reviewed" confirmedAt="2026-12-01T00:00:00Z" />
          <StalenessBadge kind="reviewed" confirmedAt={null} />
        </div>
      </Shell>
    ),
  },
  {
    name: 'help-panel-stale',
    routes: [],
    render: () => <HelpPanel content={{ ...CONTENT, stale: true }} onClose={() => undefined} />,
  },
  {
    name: 'help-panel-reviewed',
    routes: [],
    render: () => <HelpPanel content={CONTENT} onClose={() => undefined} />,
  },
]
