/** Harness fixtures of T-5114: the screens that show a date typed in the shared field
 *  (platform design rule 10, letflow-design/platform/NOTES.md "Date and time"; GUI audit F23).
 *
 *  Screens: date-field-dynamic-form (the date of a process form), date-field-entity-record-form
 *  (the date of an entity record), date-field-event-history-panel (the From/To filters of the
 *  instance history). Invented data. The field reads the language of the harness from the
 *  UI-language store, so the ru screen shows DD-MM-YYYY.
 */
import { useState, type ReactElement } from 'react'
import { IntlProvider } from 'react-intl'
import { AuthContext, type AuthContextValue } from '@/auth/AuthContext'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import { DynamicFormRenderer } from '@/components/forms/DynamicFormRenderer'
import { EntityRecordForm } from '@/components/entities/EntityRecordForm'
import { EventHistoryPanel } from '@/components/instances/EventHistoryPanel'
import type { EntityDefinition, UserSession } from '@/types/api'
import type { FixtureRoute, HarnessScreen } from '../types'

const FORM_SCHEMA = {
  type: 'object',
  properties: {
    dueDate: { type: 'date', title: 'Due date' },
    plannedStart: { type: 'string', format: 'date-time', title: 'Planned start' },
  },
}

const DEFINITION: EntityDefinition = {
  id: 'def-t5114',
  name: 'event',
  display_name: 'Event',
  definition: {
    name: 'event',
    display_name: 'Event',
    fields: [{ name: 'dueDate', type: 'date', required: false, queried: true }],
  },
  content_hash: 'deadbeef',
  logical_shape_version: 'cafebabe',
  artifact_version_id: 'av-1',
  status: 'active',
  inserted_at: '2026-01-01T00:00:00Z',
}

const EMPTY = { items: [], next_cursor: null, count: 0 }

const routes: FixtureRoute[] = [
  {
    match: (p, m) => /^\/api\/v1\/instances\/[^/]+\/(history|timeline)$/.test(p) && m === 'GET',
    reply: () => ({ status: 200, body: EMPTY }),
  },
  {
    match: (p, m) => p.startsWith('/api/v1/') && m === 'GET',
    reply: () => ({ status: 200, body: EMPTY }),
  },
]

const AUTH = {
  session: { token: 'h.e30.s', tenant_id: 'harness-tenant' } as unknown as UserSession,
  isAuthenticated: true,
} as unknown as AuthContextValue

const ACCESS = {
  status: 'ready' as const,
  info: {
    roles: [],
    platform_tenant: false,
    user_id: 'u-harness',
    permissions: ['InstancesRead', 'DefinitionsRead'],
  },
}

function withAuth(children: ReactElement): ReactElement {
  return (
    <AuthContext.Provider value={AUTH}>
      <AccessStateProvider state={ACCESS}>{children}</AccessStateProvider>
    </AuthContext.Provider>
  )
}

function DynamicForm(): ReactElement {
  const [submitted, setSubmitted] = useState<string>('')
  return (
    <div className="lf-main">
      <main className="lf-content">
        <h2>Purchase request</h2>
        <DynamicFormRenderer
          formSchema={FORM_SCHEMA}
          submitLabel="Complete task"
          onSubmit={async (values) => setSubmitted(JSON.stringify(values))}
        />
        <p data-testid="submitted">{submitted}</p>
      </main>
    </div>
  )
}

function EntityForm(): ReactElement {
  const [submitted, setSubmitted] = useState<string>('')
  return (
    <IntlProvider locale="en" messages={{}}>
      <div className="lf-main">
        <main className="lf-content">
          <h2>Event</h2>
          <EntityRecordForm
            definition={DEFINITION}
            fieldTitles={{ dueDate: 'Due date' }}
            onSubmit={(values) => setSubmitted(JSON.stringify(values))}
            onCancel={() => setSubmitted('')}
            submitLabel="Create"
            cancelLabel="Cancel"
          />
          <p data-testid="submitted">{submitted}</p>
        </main>
      </div>
    </IntlProvider>
  )
}

function HistoryPanel(): ReactElement {
  return (
    <div className="lf-main">
      <main className="lf-content">
        <h2>History</h2>
        <EventHistoryPanel instanceId="inst-t5114" />
      </main>
    </div>
  )
}

export const dateFieldScreens: HarnessScreen[] = [
  {
    name: 'date-field-dynamic-form',
    routes,
    render: () => withAuth(<DynamicForm />),
  },
  {
    name: 'date-field-entity-record-form',
    routes,
    render: () => withAuth(<EntityForm />),
  },
  {
    name: 'date-field-event-history-panel',
    routes,
    render: () => withAuth(<HistoryPanel />),
  },
]
