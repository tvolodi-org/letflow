/** Harness fixtures of the Webhooks screen (T-5108). `webhooks` = the list of subscriptions;
 *  `webhooks-create` = the create form open; `webhooks-empty` = no subscriptions. */
import { useEffect, useRef, type ReactElement } from 'react'
import { AuthContext, type AuthContextValue } from '@/auth/AuthContext'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import WebhooksPage from '@/pages/dlq/WebhooksPage'
import type { UserSession } from '@/types/api'
import { holdHarnessReady } from '../fixtureFetch'
import type { FixtureRoute, HarnessScreen } from '../types'

const AUTH = {
  session: { token: 'h.' + btoa(JSON.stringify({ sub: 'u1' })) + '.s', tenant_id: 'harness-tenant' } as unknown as UserSession,
  isAuthenticated: true,
} as unknown as AuthContextValue
const ACCESS = {
  status: 'ready' as const,
  info: { roles: [], platform_tenant: false, user_id: 'u1', permissions: [] },
}

const SUBSCRIPTIONS = [
  {
    id: 'wh-1',
    subscription_id: 'wh-1',
    target_url: 'https://erp.example.com/hooks/bpm',
    event_types: ['task.completed', 'instance.completed'],
    status: 'ACTIVE',
    created_at: '2026-01-05T09:00:00Z',
  },
  {
    id: 'wh-2',
    subscription_id: 'wh-2',
    target_url: 'https://reports.example.com/hooks/bpm',
    event_types: ['instance.errored'],
    status: 'PAUSED',
    created_at: '2026-01-06T09:00:00Z',
  },
]

const listRoute: FixtureRoute = {
  match: (p, m) => m === 'GET' && p.endsWith('/webhooks/subscriptions'),
  reply: (state) => ({ status: 200, body: { items: state === 'empty' ? [] : SUBSCRIPTIONS } }),
}

/** Clicks through the page after it has drawn, one step per tick; `steps` receive the page root. */
function Driver({ steps }: { steps: Array<(root: HTMLElement) => boolean> }): ReactElement {
  const ref = useRef<HTMLDivElement>(null)
  useEffect(() => {
    let i = 0
    const release = holdHarnessReady()
    const t = window.setInterval(() => {
      const root = ref.current
      if (!root) return
      if (i >= steps.length) {
        window.clearInterval(t)
        window.setTimeout(release, 600)
        return
      }
      if (steps[i](root)) i += 1
    }, 150)
    return () => {
      window.clearInterval(t)
      release()
    }
  }, [steps])
  return (
    <div ref={ref}>
      <AuthContext.Provider value={AUTH}>
        <AccessStateProvider state={ACCESS}>
          <div className="lf-main">
            <main className="lf-content">
              <WebhooksPage />
            </main>
          </div>
        </AccessStateProvider>
      </AuthContext.Provider>
    </div>
  )
}

// Opens the create form of the screen (the primary button of the page header, whatever the language of the shot).
const openCreate = () => (root: HTMLElement) => {
  const header = root.querySelector('h2')?.parentElement
  const b = header?.querySelector<HTMLButtonElement>('span button')
  b?.click()
  return Boolean(b)
}

export const webhooksScreens: HarnessScreen[] = [
  {
    name: 'webhooks',
    routes: [listRoute],
    render: () => <Driver steps={[]} />,
  },
  {
    name: 'webhooks-create',
    routes: [listRoute],
    render: () => <Driver steps={[openCreate()]} />,
  },
]
