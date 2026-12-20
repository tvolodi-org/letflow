// @vitest-environment jsdom
/** T-4821 (tenant-defined roles 3/3): the role picker of a group — built-in and custom roles in one list, bind through
 *  the existing role routes, move when another group holds the name. */
import { describe, it, expect, vi, afterEach, beforeEach } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { render, screen, cleanup, fireEvent, waitFor } from '@testing-library/react'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import type { Role } from '@/types/api'
expect.extend(jestDomMatchers)

const bind = vi.fn()
const rebind = vi.fn()
vi.mock('@/api/identity', () => ({
  rolesApi: { bind: (n: string, g: string) => bind(n, g), rebind: (i: string, g: string, r: string) => rebind(i, g, r) },
}))
vi.mock('@/api/customRoles', () => ({
  customRolesApi: { list: () => Promise.resolve({ roles: [{ name: 'HR clerk', permissions: ['HrAccess'], bound_groups: 0 }] }) },
}))
vi.mock('@/api/roleGrants', async () => {
  const { STOREKEEPER_ROLE } = await import('@/auth/access')
  return { roleGrantsApi: { get: () => Promise.resolve({ roles: {}, grantable: { [STOREKEEPER_ROLE]: ['AssetsRead'] } }) } }
})
vi.mock('@/api/useTenantScopedQueryKeys', () => ({
  useTenantScopedQueryKeys: () => ({
    admin: { customRoles: () => ['cr'], roleGrants: () => ['rg'], roles: () => ['roles'], groups: () => ['groups'] },
  }),
}))

import GroupRoleBinding from '../GroupRoleBinding'

const role = (name: string, group_id: string): Role =>
  ({ id: `id-${name}`, name, is_system: false, permissions: [], kind: 'platform_role', group_id })

function renderIt(roles: Role[]) {
  const qc = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  return render(<QueryClientProvider client={qc}><GroupRoleBinding groupId="g1" roles={roles} /></QueryClientProvider>)
}

describe('GroupRoleBinding', () => {
  beforeEach(() => { bind.mockReset(); rebind.mockReset() })
  afterEach(cleanup)

  it('lists built-in and custom roles, the custom one by its stored name, and binds it', async () => {
    bind.mockResolvedValue({})
    renderIt([])
    await screen.findByRole('option', { name: 'HR clerk' })
    expect(screen.getAllByRole('option').length).toBe(3) // placeholder + built-in + custom
    expect(screen.getByTestId('group-role-bind')).toBeDisabled()
    fireEvent.change(screen.getByRole('combobox'), { target: { value: 'HR clerk' } })
    fireEvent.click(screen.getByTestId('group-role-bind'))
    await waitFor(() => expect(bind).toHaveBeenCalledWith('HR clerk', 'g1'))
    expect(await screen.findByText('The group now gives this role.')).toBeInTheDocument()
  })

  it('does not offer a role the group already holds', async () => {
    renderIt([role('HR clerk', 'g1')])
    await screen.findByRole('option', { name: 'Storekeeper' })
    expect(screen.queryByRole('option', { name: 'HR clerk' })).not.toBeInTheDocument()
  })

  it('role_already_bound offers to move it, and the move rebinds to this group', async () => {
    bind.mockRejectedValue({ status: 409, message: 'x', code: '409', details: { detail: 'role_already_bound' } })
    rebind.mockResolvedValue({})
    renderIt([role('HR clerk', 'g2')])
    await screen.findByRole('option', { name: 'HR clerk' })
    fireEvent.change(screen.getByRole('combobox'), { target: { value: 'HR clerk' } })
    fireEvent.click(screen.getByTestId('group-role-bind'))
    fireEvent.click(await screen.findByTestId('group-role-move'))
    await waitFor(() => expect(rebind).toHaveBeenCalledWith('id-HR clerk', 'g1', expect.any(String)))
  })

  it('another refusal shows the plain error and changes nothing', async () => {
    bind.mockRejectedValue({ status: 500, message: 'x', code: '500' })
    renderIt([])
    await screen.findByRole('option', { name: 'HR clerk' })
    fireEvent.change(screen.getByRole('combobox'), { target: { value: 'HR clerk' } })
    fireEvent.click(screen.getByTestId('group-role-bind'))
    expect(await screen.findByText('Could not bind the role. Nothing was changed.')).toBeInTheDocument()
  })
})
