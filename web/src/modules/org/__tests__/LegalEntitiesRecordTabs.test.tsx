// @vitest-environment jsdom
/** T-4411 (row W3, the owner rule of 15 Dec 2026): the tabs that other modules contribute to the record of a
 *  legal company. The Company signer is a setting of the company, so it is the tab `Signers` of that record:
 *  the tab shows only when the module that contributes it is installed and the caller holds its permission. */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, screen } from '@testing-library/react'
import { fakeServer, rec, renderOrg } from './orgTestKit'
import type { AccessState } from '@/auth/access/types'

expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid-org' }, isAuthenticated: true }),
}))
const clientMock = vi.hoisted(() => ({ post: vi.fn(), patch: vi.fn(), get: vi.fn() }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))

const ACTIVE = rec('le-1', 'org_legal_entity', { code: 'LE1', name: 'Alpha LLP', bin: '123456789012' })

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

/** Opens the record of the company (the tree on the left, the record in the panel on the right). */
async function openRecord() {
  await screen.findByText('Alpha LLP')
  fireEvent.click(screen.getByText('Alpha LLP'))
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
    renderOrg('/admin/org/legal-entities', withHr)
    await openRecord()

    expect(await screen.findByRole('tab', { name: 'Signers' })).toBeInTheDocument()
    // the tab of the data of the company is there too
    expect(screen.getByRole('tab', { name: 'Main' })).toBeInTheDocument()
  })

  it('shows no tab of the Company signer to a caller without the HR permission', async () => {
    server(['org', 'hr'])
    renderOrg('/admin/org/legal-entities', withoutHr)
    await openRecord()

    // no panel, no strip of tabs at all
    expect(screen.queryByRole('tab', { name: 'Main' })).not.toBeInTheDocument()
    expect(screen.queryByRole('tab', { name: 'Signers' })).not.toBeInTheDocument()
  })

  it('shows no tab of the Company signer when the hr module is not installed', async () => {
    server(['org'])
    renderOrg('/admin/org/legal-entities', withHr)
    await openRecord()

    expect(screen.queryByRole('tab', { name: 'Main' })).not.toBeInTheDocument()
    expect(screen.queryByRole('tab', { name: 'Signers' })).not.toBeInTheDocument()
  })
})
