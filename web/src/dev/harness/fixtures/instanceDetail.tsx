/** Harness fixtures of T-1753: the Instance detail page (ru/kk completeness sweep), through the real page and hooks
 *  with fixture answers. Screens: instance-detail (history tab), instance-detail-graph, instance-detail-timeline,
 *  instance-detail-history (T-5459, point 6: the tab of the history, with the events of the history).
 *  The tab is entered by clicking its button (matched by the catalogue label of the harness language). Invented data.
 *  The screen of the tab of the timeline answers one row (T-5459), so the picture shows the avatar of a row and the
 *  name of the actor. */
import { useEffect, useRef, type ReactElement } from 'react'
import { AuthContext, type AuthContextValue } from '@/auth/AuthContext'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import InstanceDetailPage from '@/pages/instances/InstanceDetailPage'
import { instanceDetailMessages } from '@/pages/instances/instanceDetailMessages'
import type { UserSession } from '@/types/api'
import type { FixtureRoute, HarnessLang, HarnessScreen } from '../types'

const GRAPH = {
  nodes: [
    { id: 'start', node_type: 'START', label: null, attributes: null },
    { id: 'submit', node_type: 'HUMAN_TASK', label: 'Submit purchase request', attributes: null },
    { id: 'end', node_type: 'END', label: null, attributes: null },
  ],
  edges: [
    { id: 'e1', source: 'start', target: 'submit' },
    { id: 'e2', source: 'submit', target: 'end' },
  ],
}

const EMPTY = { items: [], next_cursor: null, count: 0 }

/** T-5459, point 6: two events of the history, so the table of the history stands on the page of the
 *  process at 390 px — the picture that proves the page itself never scrolls sideways. */
const HISTORY_EVENTS = [
  { event_id: 'ev-1', sequence_number: 1, event_type: 'INSTANCE_STARTED', actor_id: null, created_at: '2026-11-09T09:00:00Z', payload: {} },
  { event_id: 'ev-2', sequence_number: 2, event_type: 'NODE_ENTERED', actor_id: null, created_at: '2026-11-09T09:30:00Z', payload: { node_id: 'submit' } },
]

/** T-5459: one row of the timeline, so the screen of the tab shows the avatar of a row and the name
 *  of the actor. The actor is the platform itself: the server sends the literal "system" for an event
 *  nobody did (`Letflow.Instances.resolve_actor_display_name/3`), so the screen shows the word of the
 *  catalogue and not the English of the server. Invented data. */
const TIMELINE_EVENTS = [
  {
    event_type: 'NODE_ENTERED',
    timestamp: '2026-11-09T09:30:00Z',
    actor_display_name: 'system',
    description: 'Entered HUMAN_TASK submit',
    instance_id: 'inst-detail',
    event_id: 'ev-1',
    sequence_num: 1,
    task_id: null,
    node_id: 'submit',
    metadata: {},
  },
]

const instanceRoutes: FixtureRoute[] = [
  {
    match: (p, m) => /^\/api\/v1\/instances\/[^/]+$/.test(p) && m === 'GET',
    reply: (state) =>
      state === 'empty'
        ? { status: 200, body: { instance_id: 'inst-detail', id: 'inst-detail', definition_id: 'def-detail', status: 'COMPLETED', current_nodes: [], definition_snapshot: null, variables: {}, correlation_key: null, started_at: '2026-11-09T09:00:00Z', completed_at: '2026-11-09T12:10:00Z' } }
        : {
            status: 200,
            body: {
              id: 'inst-detail',
              instance_id: 'inst-detail',
              definition_id: 'def-detail',
              status: 'ACTIVE',
              current_nodes: ['submit'],
              definition_snapshot: GRAPH,
              variables: { amount: 120000, requester: 'A. Example' },
              correlation_key: 'PR-2026-0042',
              started_at: '2026-11-09T09:00:00Z',
              updated_at: '2026-11-09T09:30:00Z',
              completed_at: null,
            },
          },
  },
  {
    match: (p, m) => p.startsWith('/api/v1/definitions/') && m === 'GET',
    reply: () => ({ status: 200, body: { id: 'def-detail', name: 'Purchase request', version: '3', status: 'ACTIVE', graph: GRAPH } }),
  },
  {
    match: (p, m) => p === '/api/v1/tasks' && m === 'GET',
    reply: (state) => ({
      status: 200,
      body:
        state === 'empty'
          ? EMPTY
          : { items: [{ id: 'task-0001-aaaa', instance_id: 'inst-detail', token_id: 't1', node_id: 'submit', node_name: 'Submit purchase request', status: 'PENDING', assignee_ref: 'u-requester', created_at: '2026-11-09T09:00:00Z' }], next_cursor: null, count: 1 },
    }),
  },
  {
    match: (p, m) => /^\/api\/v1\/instances\/[^/]+\/history$/.test(p) && m === 'GET',
    reply: () => ({ status: 200, body: HISTORY_EVENTS }),
  },
  {
    match: (p, m) => /^\/api\/v1\/instances\/[^/]+\/timeline$/.test(p) && m === 'GET',
    reply: () => ({ status: 200, body: EMPTY }),
  },
]

const catchAll: FixtureRoute = {
  match: (p, m) => p.startsWith('/api/v1/') && m === 'GET',
  reply: () => ({ status: 200, body: EMPTY }),
}

const routes: FixtureRoute[] = [...instanceRoutes, catchAll]

/** The routes of the screen of the tab of the timeline: the screen answers one row of the timeline,
 *  so the picture shows the avatar of a row and the name of the actor (T-5459). The other screens
 *  keep the empty timeline, so the tabs stand apart. */
const timelineRoutes: FixtureRoute[] = [
  ...instanceRoutes.filter((r) => !r.match('/api/v1/instances/inst-detail/timeline', 'GET')),
  {
    match: (p, m) => /^\/api\/v1\/instances\/[^/]+\/timeline$/.test(p) && m === 'GET',
    reply: () => ({ status: 200, body: { items: TIMELINE_EVENTS, next_cursor: null, count: TIMELINE_EVENTS.length } }),
  },
  catchAll,
]

const AUTH = {
  session: { token: 'h.e30.s', tenant_id: 'harness-tenant' } as unknown as UserSession,
  isAuthenticated: true,
} as unknown as AuthContextValue
const ACCESS = {
  status: 'ready' as const,
  info: { roles: [], platform_tenant: false, user_id: 'u-harness', permissions: ['InstancesRead', 'InstancesCancel', 'DefinitionsRead'] },
}

type Tab = 'tabGraph' | 'tabTimeline' | 'tabHistory' | null

function TabEntry({ tab, lang, children }: { tab: Tab; lang: HarnessLang; children: ReactElement }) {
  const ref = useRef<HTMLDivElement>(null)
  useEffect(() => {
    if (!tab) return
    const label = instanceDetailMessages[lang][tab]
    const id = window.setInterval(() => {
      const btn = Array.from(ref.current?.querySelectorAll('button') ?? []).find((b) => b.textContent?.trim() === label)
      if (btn) {
        btn.click()
        window.clearInterval(id)
      }
    }, 100)
    return () => window.clearInterval(id)
  }, [tab, lang])
  // T-5459, point 6: this div is the item of the grid of the content column (`.lf-content`) — in the
  // product the page itself is that item, here the wrapper of the tab is. Without `min-width: 0` it
  // takes the width of its widest child (the table of the history of 640 px) and the page scrolls
  // sideways on a phone.
  return <div ref={ref} style={{ minWidth: 0 }}>{children}</div>
}

function screen(name: string, tab: Tab, screenRoutes: FixtureRoute[] = routes): HarnessScreen {
  return {
    name,
    initialPath: '/instances/inst-detail',
    routePattern: '/instances/:id',
    routes: screenRoutes,
    render: ({ lang }) => (
      <AuthContext.Provider value={AUTH}>
        <AccessStateProvider state={ACCESS}>
          <TabEntry tab={tab} lang={lang}>
            <InstanceDetailPage />
          </TabEntry>
        </AccessStateProvider>
      </AuthContext.Provider>
    ),
  }
}

export const instanceDetailScreens: HarnessScreen[] = [
  screen('instance-detail', null),
  screen('instance-detail-graph', 'tabGraph'),
  screen('instance-detail-timeline', 'tabTimeline', timelineRoutes),
  screen('instance-detail-history', 'tabHistory'),
]
