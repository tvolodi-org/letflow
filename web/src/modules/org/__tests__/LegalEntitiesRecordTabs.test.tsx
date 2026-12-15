// @vitest-environment jsdom
/** T-4411 (row W3, the owner rule of 15 Dec 2026): the tabs that other modules contribute to the record of a
 *  legal company. The Company signer is a setting of the company, so it is the tab `Signers` of that record:
 *  the tab shows only when the module that contributes it is installed and the caller holds its permission.
 *
 *  The panel of the test is a STUB, not the panel of the HR module: the org module may not import the code of
 *  another module (the boundary lint of ISS-0845 denies the sibling module folders under
 *  `src/modules/org`), so the test proves the HOST side (the org record shows a contributed tab under the
 *  rules) and the hr test proves the WIRING (the registry carries the Company signer as that tab). */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, render, screen } from '@testing-library/react'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { MemoryRouter, useRoutes } from 'react-router-dom'
import { fakeServer, rec } from './orgTestKit'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import { RecordPanelsProvider } from '@/components/routing/RecordPanelsProvider'
import { orgRouteObjects } from '../orgRoutes'
import type { AccessState } from '@/auth/access/types'
import type { RecordPanelContribution } from '@/modules/types'

expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid-org' }, isAuthenticated: true }),
}))
const clientMock = vi.hoisted(() => ({ post: vi.fn(), patch: vi.fn(), get: vi.fn() }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))

const ACTIVE = rec('le-1', 'org_legal_entity', { code: 'LE1', name: 'Alpha LLP', bin: '123456789012' })

/** The contribution of another module to this record (the stub of the Company signer). */
const PANELS: RecordPanelContribution[] = [
  {
    moduleId: 'hr',
    hostType: 'org_legal_entity',
    tabId: 'signers',
    permission: 'HrAccess',
    label: () => 'Signers',
    panel: () => <div data-testid="stub-panel">the panel of the other module</div>,
  },
]

const withHr: AccessState = {
  status: 'ready',
  info: { roles: [], platform_tenant: false, permissions: ['OrgStructureWrite', 'HrAccess'] },
}
const withoutHr: AccessState = {
  status: 'ready',
  info: { roles: [], platform_tenant: false, permissions: ['OrgStructureWrite'] },
}

/** The installed modules of the tenant and the periods of the company (the panel behind the tab). */
function server(installed: string[]) {
  fakeServer(clientMock, { org_legal_entity: [ACTIVE] })
  clientMock.get.mockImplementation(async (path: string) => {
    if (path === '/api/v1/me/modules') {
      return { installed_modules: installed.map((module_id) => ({ module_id, version: '1' })) }
    }
    if (path === '/api/v1/modules/hr/signers') return { items: [] }
    return {}
  })
}

function Routes() {
  return useRoutes(orgRouteObjects)
}

/** Opens the record of the company (the tree on the left, the record in the panel on the right). */
async function openRecord() {
  await screen.findByText('Alpha LLP')
  fireEvent.click(screen.getByText('Alpha LLP'))
}

/** Renders the org screen with the contributions of the other modules around it (the way the registry does). */
function renderOrgWithPanels(path: string, access: AccessState) {
  render(
    <QueryClientProvider client={new QueryClient({ defaultOptions: { queries: { retry: false } } })}>
      <AccessStateProvider state={access}>
        <RecordPanelsProvider panels={PANELS}>
          <MemoryRouter initialEntries={[path]}>
            <Routes />
          </MemoryRouter>
        </RecordPanelsProvider>
      </AccessStateProvider>
    </QueryClientProvider>,
  )
}

beforeEach(() => {
  clientMock.post.mockReset()
  clientMock.patch.mockReset()
  clientMock.get.mockReset()
})
afterEach(() => cleanup())

describe('the tabs of the record of a legal company', () => {
  it('shows the tab of the Company signer to a holder when the hr module is installed', async () => {
    server(['org', 'hr'])
    renderOrgWithPanels('/admin/org/legal-entities', withHr)
    await openRecord()

    expect(await screen.findByRole('tab', { name: 'Signers' })).toBeInTheDocument()
    // the tab of the data of the company is there too
    expect(screen.getByRole('tab', { name: 'Main' })).toBeInTheDocument()
  })

  it('shows the panel of the other module when its tab is open', async () => {
    server(['org', 'hr'])
    renderOrgWithPanels('/admin/org/legal-entities', withHr)
    await openRecord()

    fireEvent.click(await screen.findByRole('tab', { name: 'Signers' }))
    expect(await screen.findByTestId('stub-panel')).toBeInTheDocument()
  })

  it('shows no tab of the Company signer to a caller without the HR permission', async () => {
    server(['org', 'hr'])
    renderOrgWithPanels('/admin/org/legal-entities', withoutHr)
    await openRecord()

    // no panel, no strip of tabs at all
    expect(screen.queryByRole('tab', { name: 'Main' })).not.toBeInTheDocument()
    expect(screen.queryByRole('tab', { name: 'Signers' })).not.toBeInTheDocument()
  })

  it('shows no tab of the Company signer when the hr module is not installed', async () => {
    server(['org'])
    renderOrgWithPanels('/admin/org/legal-entities', withHr)
    await openRecord()

    expect(screen.queryByRole('tab', { name: 'Main' })).not.toBeInTheDocument()
    expect(screen.queryByRole('tab', { name: 'Signers' })).not.toBeInTheDocument()
  })
})
