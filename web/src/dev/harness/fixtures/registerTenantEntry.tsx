/** Harness fixtures of T-3403: the register-tenant entry of the server's menu replaces the static nav item.
 *
 *  `register-tenant-entry` — the platform side nav with the server-driven entry of `platform.register_tenant` (the
 *  definition v4 writes it; the seed writes v4 only when LETFLOW_SEED_REGISTER_TENANT_V4=true, off by default):
 *  the entry is in the Platform group and the static "Register Tenant" item is NOT shown.
 *  `register-tenant-old` — the same shell with a menu that carries no such entry: the static item is there, exactly
 *  as before (the switch off: v3 is seeded, and nothing changes).
 *
 *  The real AppShell and the real route tree; invented data only. The shell is imported lazily: its import chain
 *  reads `window` at import, and the harness registry is imported by node-environment tests. */
import { lazy, Suspense } from 'react'
import type { FixtureRoute, HarnessScreen } from '../types'

const Shell = lazy(() => import('./registerTenantEntryShell').then((m) => ({ default: m.RegisterTenantEntryShell })))

/** The entry of the definition v4 (lib/letflow/platform_processes/definition_v4.ex): the platform group, three languages. */
const REGISTER_TENANT_ENTRY = {
  name: 'platform.register_tenant',
  group: 'platform',
  may_start: true,
  label: { en: 'Register tenant', ru: 'Регистрация организации', kk: 'Ұйымды тіркеу' },
}
const LEAVE_ENTRY = {
  name: 'leave_request',
  group: 'work',
  may_start: true,
  label: { en: 'Leave request', ru: 'Заявление на отпуск', kk: 'Демалысқа өтініш' },
}

const routes = (items: unknown[]): FixtureRoute[] => [
  { match: (p) => p === '/health', reply: () => ({ status: 200, body: { status: 'ok' } }) },
  { match: (p) => p === '/api/v1/me/modules', reply: () => ({ status: 200, body: { installed_modules: [] } }) },
  { match: (p) => p === '/api/v1/definitions/startable', reply: () => ({ status: 200, body: { items, truncated: false } }) },
  { match: (p) => p.startsWith('/api/'), reply: () => ({ status: 200, body: { items: [], rows: [], next_cursor: null, count: 0 } }) },
]

const screen = (name: string, items: unknown[]): HarnessScreen => ({
  name,
  routes: routes(items),
  render: () => (
    <Suspense fallback={null}>
      <Shell screen={name} at="/instances" />
    </Suspense>
  ),
})

export const registerTenantEntryScreens: HarnessScreen[] = [
  screen('register-tenant-entry', [LEAVE_ENTRY, REGISTER_TENANT_ENTRY]),
  screen('register-tenant-old', [LEAVE_ENTRY]),
]
