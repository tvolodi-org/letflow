/** Harness fixtures of process binding B8 (T-4881): the bind block of the definition screen, the strip of a module
 *  screen and the "Runs" column of the process list. One screen name per state. Invented data. */
import type { ReactElement } from 'react'
import type { ProcessDefinition } from '@/types/api'
import DefinitionListPage from '@/pages/definitions/DefinitionListPage'
import { ProcessBindingBlock } from '@/components/processBindings/ProcessBindingBlock'
import { ProcessBindingStrip } from '@/components/processBindings/ProcessBindingStrip'
import { PageHeader } from '@/components/ui/PageHeader'
import { AuthContext, type AuthContextValue } from '@/auth/AuthContext'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import type { AccessState } from '@/auth/access/types'
import type { FixtureRoute, HarnessScreen } from '../types'

const AUTH = { session: { token: 'harness', tenant_id: 'harness-tenant' }, isAuthenticated: true } as unknown as AuthContextValue
const ACCESS: AccessState = {
  status: 'ready',
  info: { roles: [], platform_tenant: false, permissions: ['DefinitionsWrite', 'DefinitionsRead', 'ProcessBindingsManage', 'MyAccessRead'] },
}

const def = (id: string, name: string, version: string, status: ProcessDefinition['status'], owner_module?: string): ProcessDefinition => ({
  id, name, version, status, graph: { nodes: [], edges: [] }, description: '', owner_module,
  created_by: '7c1f0a52-3d0e-4b0a-9c3a-1f4d2e8b6a10', created_at: '2026-11-05T09:30:00Z', updated_at: '2026-11-05T09:30:00Z',
})
const STANDARD = def('std-1', 'stock_receipt', '3', 'ACTIVE', 'stock')
const COPY = def('copy-1', 'stock_receipt-copy', '1', 'ACTIVE')
const DRAFT_COPY = def('copy-2', 'stock_receipt-copy', '1', 'DRAFT')
const BOUND = {
  standard_key: 'stock_receipt', definition_id: 'copy-1', based_on_key: 'stock_receipt', based_on_version: 2,
  changed_by: 'u-1', changed_at: '2026-12-10T09:00:00Z', reason: 'The director signs every receipt',
}

function routesOf(bound: boolean, listStatus = 200): FixtureRoute[] {
  return [
    {
      match: (p, m) => m === 'GET' && p === '/api/v1/process-bindings',
      reply: () => (listStatus === 200 ? { status: 200, body: { items: bound ? [BOUND] : [] } } : { status: listStatus, body: { status: listStatus, message: 'error' } }),
    },
    { match: (p, m) => m === 'GET' && p === '/api/v1/definitions/active/stock_receipt', reply: () => ({ status: 200, body: STANDARD }) },
    { match: (p, m) => m === 'GET' && p === '/api/v1/definitions/copy-1', reply: () => ({ status: 200, body: COPY }) },
    {
      match: (p, m) => m === 'GET' && p === '/api/v1/definitions',
      reply: () => ({ status: 200, body: { items: [STANDARD, COPY, def('a2', 'leave-approval', '1', 'ACTIVE')], next_cursor: null } }),
    },
  ]
}

function shell(children: ReactElement): ReactElement {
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

const block = (name: string, d: ProcessDefinition, bound: boolean, listStatus = 200): HarnessScreen => ({
  name,
  routes: routesOf(bound, listStatus),
  render: () => shell(<><PageHeader eyebrow="Process" title={d.name} /><ProcessBindingBlock def={d} /></>),
})

export const processBindingScreens: HarnessScreen[] = [
  block('pb-block', COPY, false),
  block('pb-block-bound', COPY, true),
  block('pb-block-draft', DRAFT_COPY, false),
  block('pb-block-error', COPY, false, 500),
  {
    name: 'pb-strip',
    routes: routesOf(true),
    render: () => shell(<><PageHeader eyebrow="Stock" title="Documents" lede="Receipts, issues and transfers" /><ProcessBindingStrip keyPrefix="stock_" /></>),
  },
  { name: 'pb-list', routes: routesOf(true), render: () => shell(<DefinitionListPage />) },
]
