// @vitest-environment jsdom
/** T-4821 (tenant-defined roles 3/3): the user page line — custom roles held through the user's groups, read only. */
import { describe, it, expect, vi, afterEach } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { render, screen, cleanup } from '@testing-library/react'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import type { Role } from '@/types/api'
expect.extend(jestDomMatchers)

vi.mock('@/api/customRoles', () => ({
  customRolesApi: { list: () => Promise.resolve({ roles: [{ name: 'HR clerk', permissions: [], bound_groups: 1 }] }) },
}))
vi.mock('@/api/useTenantScopedQueryKeys', () => ({
  useTenantScopedQueryKeys: () => ({ admin: { customRoles: () => ['cr'] } }),
}))

import UserCustomRolesLine from '../UserCustomRolesLine'
import { STOREKEEPER_ROLE } from '@/auth/access'

const role = (name: string, group_id: string): Role =>
  ({ id: name, name, is_system: false, permissions: [], kind: 'platform_role', group_id })
const groups = [{ id: 'g1', label: 'HR clerks' }, { id: 'g2', label: 'Others' }]

function renderIt(groupIds: string[], roles: Role[]) {
  const qc = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  return render(<QueryClientProvider client={qc}><UserCustomRolesLine groupIds={groupIds} roles={roles} groups={groups} /></QueryClientProvider>)
}

describe('UserCustomRolesLine', () => {
  afterEach(cleanup)
  it('names the custom role with the group it comes through', async () => {
    renderIt(['g1'], [role('HR clerk', 'g1')])
    expect(await screen.findByTestId('admin-user-custom-roles')).toHaveTextContent('Custom roles from groups: HR clerk (HR clerks)')
  })
  it('a member of another group holds none, and a built-in role bound to the group is not listed', async () => {
    renderIt(['g2'], [role('HR clerk', 'g1'), role(STOREKEEPER_ROLE, 'g2')])
    expect(await screen.findByTestId('admin-user-custom-roles')).toHaveTextContent('No custom roles from groups.')
  })
})
