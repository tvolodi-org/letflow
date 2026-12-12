/** Harness fixture of T-4484: the tenants screen with the row action "Resend invitation / reset first
 *  administrator". Five screens: the list with the action, the confirm step (naming the tenant and
 *  the administrator address), the result panel with the one-time password (the mail failed), the
 *  result panel of a mail that went out (no password), and the refusal of the action. */
import { useEffect, useRef } from 'react'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import { accessState } from '@/auth/access/fixtures'
import TenantsPage from '@/pages/admin/tenants/TenantsPage'
import { holdHarnessReady } from '../fixtureFetch'
import type { FixtureRoute, HarnessScreen } from '../types'

const TENANT = {
  slug: 'known-co',
  display_name: 'Known Co',
  idp_realm_id: 'known-realm',
  tenant_type: 'production',
  status: 'active',
  inserted_at: '2026-11-01T09:00:00Z',
  admin_email: 'owner@mail.example',
}

const routes = (mail: 'mailed' | 'failed', action: 'ok' | 'refused' = 'ok'): FixtureRoute[] => [
  {
    match: (p, m) => m === 'GET' && p === '/api/v1/tenants',
    reply: () => ({ status: 200, body: { items: [TENANT], next_cursor: null, count: 1 } }),
  },
  {
    match: (p, m) => m === 'GET' && p === '/api/v1/tenants/known-co',
    reply: () => ({ status: 200, body: TENANT }),
  },
  {
    match: (p, m) => m === 'POST' && p === '/api/v1/tenants/known-co/first-admin/reset',
    reply: () =>
      action === 'refused'
        ? // The backend answers 409 with the detail the screen turns into a readable sentence.
          { status: 409, body: { detail: 'no_first_administrator_on_record' } }
        : {
            status: 200,
            body: {
              tenant_id: '11111111-2222-3333-4444-555555555555',
              mail,
              one_time_password: mail === 'failed' ? 'One-Time-Pa55word' : null,
              admin_email: TENANT.admin_email,
            },
          },
  },
]

const wait = (ms: number) => new Promise((r) => window.setTimeout(r, ms))

async function until<T>(find: () => T | null | undefined | false, tries = 200): Promise<T | null> {
  for (let i = 0; i < tries; i++) {
    const hit = find()
    if (hit) return hit
    await wait(30)
  }
  return null
}

const byId = <E extends HTMLElement = HTMLElement>(id: string) =>
  document.querySelector<E>(`[data-testid="${id}"]`)

/** Clicks the element with the test id (the row action and the confirm button carry it themselves). */
function clickById(id: string): boolean {
  const el = byId(id)
  if (!el) return false
  const btn = el instanceof HTMLButtonElement ? el : el.querySelector('button')
  if (!btn) return false
  btn.click()
  return true
}

/** Presses the row action, and (for the result screens) the confirm button of the dialog. */
async function drive(driveTo: 'open' | 'confirm' | 'refused'): Promise<void> {
  await until(() => clickById('tenant-first-admin-known-co'))
  if (driveTo !== 'open') {
    await until(() => clickById('tenant-first-admin-confirm'))
    // The result panel answers the action; a refusal answers with the error of the confirm step.
    await until(() => byId(driveTo === 'confirm' ? 'tenant-first-admin-result' : 'tenant-first-admin-error'))
  }
  // The dialog has drawn (the address of the tenant arrives with the detail read).
  await wait(400)
}

/** Harness only: runs the driver once per mount (also under StrictMode), holding the ready signal until it has finished. */
function Driver({ drive: driveTo }: { drive: 'open' | 'confirm' | 'refused' }) {
  // StrictMode runs every effect twice on mount; a ref survives that, so the driver runs once.
  const running = useRef<Promise<void> | null>(null)
  useEffect(() => {
    const release = holdHarnessReady()
    running.current ??= drive(driveTo)
    void running.current.finally(() => window.setTimeout(release, 250))
    return release
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [])
  return null
}

function page(driver: 'none' | 'open' | 'confirm' | 'refused') {
  return () => {
    const qc = new QueryClient({ defaultOptions: { queries: { retry: false } } })
    return (
      <QueryClientProvider client={qc}>
        <AccessStateProvider state={accessState('platformAdmin')}>
          <TenantsPage />
          {driver !== 'none' && <Driver drive={driver} />}
        </AccessStateProvider>
      </QueryClientProvider>
    )
  }
}

const base = { initialPath: '/admin/tenants', routePattern: '/admin/tenants' }

export const tenantsFirstAdminScreens: HarnessScreen[] = [
  { name: 'tenants-first-admin', ...base, routes: routes('failed'), render: page('none') },
  { name: 'tenants-first-admin-confirm', ...base, routes: routes('failed'), render: page('open') },
  { name: 'tenants-first-admin-result', ...base, routes: routes('failed'), render: page('confirm') },
  { name: 'tenants-first-admin-mailed', ...base, routes: routes('mailed'), render: page('confirm') },
  { name: 'tenants-first-admin-refused', ...base, routes: routes('failed', 'refused'), render: page('refused') },
]
