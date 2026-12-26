// @vitest-environment jsdom
/**
 * T-5122 (GUI audit F27, BP-TENANT-ADMIN-08): a built-in group (one that gives a built-in role)
 * shows `Built-in` and has no Delete; the server refuses its deletion anyway (bound to a role, 409).
 * Mocked-useQuery pattern of GroupsPage.i18n.test.tsx.
 */
import { describe, it, expect, vi, afterEach } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { screen, cleanup } from '@testing-library/react'
import React from 'react'
import type { UseQueryResult } from '@tanstack/react-query'
import { TENANT_ADMIN_ROLE } from '@/auth/access'
import { renderWithAccess } from '@/auth/access/testing'
import { useUiLocaleStore, type UiLocale } from '@/i18n/uiLocaleStore'
import { groupsMessages } from '../groupsMessages'
expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({
  useAuth: vi.fn(() => ({
    session: { token: 'tok', display_name: 'Admin', loginSource: null, tenant_slug: 'demo-corp',
      tenant_display_name: 'Acme', tenant_id: 'tid-1', tenant_type: 'production' },
  })),
}))
vi.mock('react-router-dom', async () => {
  const actual = await vi.importActual<typeof import('react-router-dom')>('react-router-dom')
  return { ...actual, useNavigate: vi.fn(() => vi.fn()) }
})
vi.mock('@/api/identity', () => ({
  groupsApi: { list: vi.fn(), members: vi.fn(), addMember: vi.fn(), removeMembers: vi.fn(), create: vi.fn(), delete: vi.fn() },
  usersApi: { list: vi.fn() },
  rolesApi: { list: vi.fn() },
}))
const mockUseQuery = vi.fn()
vi.mock('@tanstack/react-query', () => ({
  useQuery: (opts: unknown) => mockUseQuery(opts),
  useMutation: () => ({ mutate: vi.fn(), mutateAsync: vi.fn(), isPending: false, isError: false, error: null }),
  useQueryClient: () => ({ invalidateQueries: vi.fn() }),
}))
vi.mock('@/api/useTenantScopedQueryKeys', () => ({
  useTenantScopedQueryKeys: vi.fn(() => ({
    admin: {
      groups: () => ['groups'], roleGrants: () => ['roleGrants'], customRoles: () => ['customRoles'],
      groupMembers: (id: string) => ['groupMembers', id], users: (f: unknown) => ['users', f], roles: () => ['roles'],
    },
  })),
}))

import GroupsPage from '../GroupsPage'

const G = (id: string) => ({ id, name: id, display_name: id, description: null })
const GROUPS = [G('g-admin'), G('g-plain'), G('g-custom')]
const ROLES = [
  { id: 'r1', name: TENANT_ADMIN_ROLE, kind: 'platform_role', group_id: 'g-admin', is_system: true, permissions: [] },
  { id: 'r2', name: 'HR_CLERK', kind: 'platform_role', group_id: 'g-custom', is_system: false, permissions: [] },
]

function install(rolesState: 'ok' | 'loading') {
  mockUseQuery.mockImplementation((o: unknown) => {
    const { queryKey } = o as { queryKey: unknown[] }
    const ok = (data: unknown) =>
      ({ data, isLoading: false, isError: false, error: null, refetch: vi.fn() }) as unknown as UseQueryResult
    switch (queryKey[0]) {
      case 'groups': return ok({ items: GROUPS, total: 3 })
      case 'roles':
        return rolesState === 'ok' ? ok({ items: ROLES })
          : ({ data: undefined, isLoading: true, isError: false, error: null, refetch: vi.fn() } as unknown as UseQueryResult)
      default: return ok(undefined)
    }
  })
}

afterEach(() => {
  cleanup()
  vi.clearAllMocks()
  useUiLocaleStore.getState().setLocaleTransient('en')
})

describe('T-5122 built-in groups have no Delete', () => {
  it('built-in group: no Delete, Built-in shown', () => {
    install('ok')
    renderWithAccess(React.createElement(GroupsPage))
    expect(screen.queryByTestId('delete-group-g-admin')).toBeNull()
    expect(screen.getByTestId('builtin-group-g-admin')).toHaveTextContent('Built-in')
    expect(screen.getByTestId('builtin-group-g-admin')).toHaveAttribute('aria-label', 'Built-in group: it cannot be deleted')
  })
  it('plain group keeps Delete', () => {
    install('ok')
    renderWithAccess(React.createElement(GroupsPage))
    expect(screen.getByTestId('delete-group-g-plain')).toBeInTheDocument()
    expect(screen.queryByTestId('builtin-group-g-plain')).toBeNull()
  })
  it('custom-role group keeps Delete', () => {
    install('ok')
    renderWithAccess(React.createElement(GroupsPage))
    expect(screen.getByTestId('delete-group-g-custom')).toBeInTheDocument()
    expect(screen.queryByTestId('builtin-group-g-custom')).toBeNull()
  })
  it('roles loading: no Delete button', () => {
    install('loading')
    renderWithAccess(React.createElement(GroupsPage))
    expect(screen.queryByTestId(/^delete-group-/)).toBeNull()
  })
  it('ru and kk word', () => {
    for (const loc of ['ru', 'kk'] as UiLocale[]) {
      useUiLocaleStore.getState().setLocaleTransient(loc)
      install('ok')
      renderWithAccess(React.createElement(GroupsPage))
      expect(screen.getByTestId('builtin-group-g-admin')).toHaveTextContent(groupsMessages[loc].builtIn)
      expect(groupsMessages[loc].builtIn).not.toBe(groupsMessages.en.builtIn)
      cleanup()
    }
    expect(groupsMessages.kk.builtIn).not.toBe(groupsMessages.ru.builtIn)
  })
})
