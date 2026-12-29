/** Harness fixtures of the codes label printing (task T-1355, E3b). Invented data only. The query route answers
 *  by entity type and the equality filters the screen sends; the label route answers a small PDF stand-in. */
import { lazy, Suspense, type ReactElement } from 'react'
import { Route, Routes } from 'react-router-dom'
import { AuthContext, type AuthContextValue } from '@/auth/AuthContext'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import type { AccessState } from '@/auth/access/types'
import CodesPage, { type CodesInitial } from '@/modules/codes/CodesPage'
import { LayoutPrefsProvider } from '@/hooks/useLayoutPrefs'
import { MENU_BASELINE } from '@/test-utils/menuBaseline'
import { BrandingProvider } from '@/theming/BrandingProvider'
import type { EntityRecord, UserSession } from '@/types/api'
import type { FixtureRoute, HarnessScreen } from '../types'

function rec(id: string, fields: Record<string, unknown>): EntityRecord {
  return {
    record_id: id,
    entity_type: 'code_tag',
    field_values: { active: true, ...fields },
    deleted: false,
    entity_def_version: '1',
    last_event_global_seq: 1,
  }
}

const CODES: EntityRecord[] = [
  rec('c1', { value: 'GATEA-BC-0001', kind: 'barcode', status: 'not_assigned' }),
  rec('c2', { value: 'GATEA-BC-0002', kind: 'barcode', status: 'assigned' }),
  rec('c3', { value: 'GATEA-QR-0001', kind: 'qr', status: 'not_assigned' }),
  rec('c4', { value: 'GATEA-QR-0002', kind: 'qr', status: 'not_assigned' }),
  rec('c5', { value: 'E280116061B9D57E00000001', kind: 'epc', status: 'not_assigned' }),
  rec('c6', { value: 'GATEA-BC-0003', kind: 'barcode', status: 'retired' }),
]

type Clause = { field: string; op: string; value?: unknown }

function answer(state: string, body: unknown) {
  const b = (body ?? {}) as { entity_type?: string; filters?: Clause[] }
  const eqs = (b.filters ?? []).filter((f) => f.op === 'eq' && f.field !== 'deleted')
  const items =
    state === 'empty' || b.entity_type !== 'code_tag'
      ? []
      : CODES.filter((r) => eqs.every((f) => r.field_values[f.field] === f.value))
  return { status: 200, body: { items, next_cursor: null } }
}

const routes: FixtureRoute[] = [
  { match: (path, method) => path === '/api/v1/entities/query' && method === 'POST', reply: (state, _p, body) => answer(state, body) },
  { match: (path, method) => path === '/api/v1/modules/codes/labels' && method === 'POST', reply: () => ({ status: 200, body: {} }) },
]

const AUTH = {
  session: { token: 'harness', tenant_id: 'harness-tenant' } as unknown as UserSession,
  isAuthenticated: true,
} as unknown as AuthContextValue
const ACCESS: AccessState = { status: 'ready', info: { roles: [], platform_tenant: false, permissions: ['CodesWrite', 'CodesRead'] } }
const SHELL_AUTH = {
  session: { token: 'harness', display_name: 'Aigerim Sarsenova', tenant_id: 'harness-tenant', tenant_slug: 'demo', tenant_display_name: 'Demo Holding', tenant_type: 'production' } as unknown as UserSession,
  isAuthenticated: true,
  isLoading: false,
  loginSource: null,
  login: async () => undefined,
  logout: () => undefined,
  setSession: () => undefined,
  switchTenant: async () => 'ok',
  switchingToTenantSlug: null,
} as AuthContextValue
/** The storekeeper: reads the codes and prints labels, writes nothing (REQ-780). */
const READER: AccessState = { status: 'ready', info: { roles: [], platform_tenant: false, permissions: ['CodesRead'] } }

function screen(name: string, initial?: CodesInitial, access: AccessState = ACCESS): HarnessScreen {
  return {
    name,
    routes,
    render: ({ lang }): ReactElement => (
      <AuthContext.Provider value={AUTH}>
        <AccessStateProvider state={access}>
          <main className="lf-content">
            <CodesPage locale={lang} initial={initial} />
          </main>
        </AccessStateProvider>
      </AuthContext.Provider>
    ),
  }
}

// Lazy: the real shell reads `window` at import (node-environment harness tests import the registry).
const AppShell = lazy(() => import('@/components/layout/AppShell').then((m) => ({ default: m.AppShell })))

/** What the real shell reads; the menu answer holds the Codes entry, which CodesRead opens (REQ-780). */
const shellRoutes: FixtureRoute[] = [
  ...routes,
  { match: (path) => path === '/health', reply: () => ({ status: 200, body: { status: 'ok' } }) },
  {
    match: (path, method) => path === '/api/v1/me/menu' && method === 'GET',
    reply: () => ({
      status: 200,
      body: {
        modules: ['codes'],
        groups: [],
        items: MENU_BASELINE.codes.map((n, i) => ({ key: `codes.item_${i}`, module: 'codes', order: (i + 1) * 10, route: n.to, permission: n.permission, label: { en: n.label, ru: 'Коды', kk: 'Кодтар' } })),
      },
    }),
  },
  { match: (path, method) => path === '/api/v1/me/modules' && method === 'GET', reply: () => ({ status: 200, body: { installed_modules: [{ module_id: 'codes', version: '0.7.0' }] } }) },
  { match: (path) => path === '/api/v1/me/preferences', reply: () => ({ status: 200, body: { preferences: {}, effective: {}, tenant_defaults: {} } }) },
  { match: (path) => path === '/api/v1/definitions/startable', reply: () => ({ status: 200, body: { items: [] } }) },
]

/** The codes screen in the REAL AppShell, with the side menu: the wide image of a list screen (T-5418). */
function shellScreen(name: string, initial: CodesInitial, access: AccessState): HarnessScreen {
  return {
    name,
    routes: shellRoutes,
    initialPath: '/admin/codes',
    render: ({ lang }): ReactElement => (
      <AuthContext.Provider value={SHELL_AUTH}>
        <BrandingProvider>
          <AccessStateProvider state={access}>
            <LayoutPrefsProvider>
              <Suspense fallback={null}>
                <Routes>
                  <Route element={<AppShell fluid />}>
                    <Route path="/admin/codes" element={<CodesPage locale={lang} initial={initial} />} />
                  </Route>
                </Routes>
              </Suspense>
            </LayoutPrefsProvider>
          </AccessStateProvider>
        </BrandingProvider>
      </AuthContext.Provider>
    ),
  }
}

export const codesLabelScreens: HarnessScreen[] = [
  screen('codes-select', { labelIds: ['c1', 'c3'] }),
  screen('codes-select-all', { labelIds: ['c1', 'c2', 'c3', 'c4'] }),
  screen('codes-labels-error', { labelIds: ['c1', 'c3'], labelFailure: 'entry' }),
  screen('codes-labels-gone', { labelIds: ['c1', 'c3'], labelFailure: 'notFound' }),
  screen('codes-limit-hint', { labelIds: ['c1', 'c2', 'c3', 'c4'], labelLimit: true }),
  screen('codes-detail-print', { selectedId: 'c1' }),
  screen('codes-storekeeper', { labelIds: ['c1', 'c3'] }, READER),
  screen('codes-storekeeper-open', { labelIds: ['c1', 'c3'], selectedId: 'c1' }, READER),
  shellScreen('codes-storekeeper-shell', { labelIds: ['c1', 'c3'] }, READER),
  shellScreen('codes-select-shell', { labelIds: ['c1', 'c3'] }, ACCESS),
  shellScreen('codes-labels-error-shell', { labelIds: ['c1', 'c3'], labelFailure: 'entry' }, ACCESS),
]
