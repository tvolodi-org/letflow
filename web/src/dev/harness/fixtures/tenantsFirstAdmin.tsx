/** Harness fixture of T-4484: the tenants screen with the row action "Resend invitation / reset first
 *  administrator". Three screens: the list with the action, the confirm step (naming the tenant and
 *  the administrator address), and the result panel with the one-time password (the mail failed). */
import { useEffect } from 'react'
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

const routes = (mail: 'mailed' | 'failed'): FixtureRoute[] => [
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
    reply: () => ({
      status: 200,
      body: {
        tenant_id: '11111111-2222-3333-4444-555555555555',
        mail,
        one_time_password: mail === 'failed' ? 'One-Time-Pa55word' : null,
        admin_email: TENANT.admin_email,
      },
    }),
  },
]

function click(testid: string): boolean {
  const host = document.querySelector(`[data-testid="${testid}"]`)
  const btn = host?.querySelector('button') ?? Array.from(document.querySelectorAll('button')).find((b) => b.textContent?.includes('Resend invitation'))
  if (!btn) return false
  ;(btn as HTMLButtonElement).click()
  return true
}

/** Presses the row action, and (for the result screen) the confirm button of the dialog. */
function Driver({ drive }: { drive: 'open' | 'confirm' }) {
  useEffect(() => {
    const release = holdHarnessReady()
    let stop = false
    let tries = 0
    const timer = window.setInterval(() => {
      if (stop) return
      if (!click('tenant-first-admin-known-co')) {
        if (++tries > 200) { window.clearInterval(timer); release() }
        return
      }
      if (drive === 'open') { window.clearInterval(timer); setTimeout(release, 500); return }
      window.setTimeout(() => {
        const ok = document.querySelector<HTMLButtonElement>('[data-testid="tenant-first-admin-confirm"]')
        ok?.click()
        window.setTimeout(() => { window.clearInterval(timer); release() }, 500)
      }, 500)
    }, 50)
    return () => { stop = true; window.clearInterval(timer); release() }
  }, [drive])
  return null
}

function page(driver: 'none' | 'open' | 'confirm') {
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
]
