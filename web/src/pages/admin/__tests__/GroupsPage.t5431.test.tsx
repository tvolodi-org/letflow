// @vitest-environment jsdom
/**
 * T-5431 (GUI audit 29 Dec, G5): the Groups screen uses the shared fields and header. One filled button at a time
 * (rule 28), and in the members dialog a ticked person stays on the screen while the administrator searches.
 * Mocked-useQuery pattern on purpose (see GroupsPage.iss0823.test.tsx: a real QueryClientProvider hangs jsdom).
 */
import { describe, it, expect, vi, afterEach } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { screen, cleanup, waitFor, within } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import React from 'react'
import { renderWithAccess } from '@/auth/access/testing'
expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({
  useAuth: vi.fn(() => ({ session: { token: 'tok', tenant_id: 'tid-1' } })),
}))

const api = vi.hoisted(() => ({ addMember: vi.fn(), applied: '', saveRefused: false }))
vi.mock('@/api/identity', () => ({
  groupsApi: { list: vi.fn(), members: vi.fn(), addMember: api.addMember, removeMembers: vi.fn(), create: vi.fn(), delete: vi.fn() },
  usersApi: { list: vi.fn() },
  rolesApi: { list: vi.fn() },
}))

const user = (n: number, name: string) => ({ id: `u-${n}`, display_name: name, email: `u${n}@example.test`, status: 'active' })
const EVERYONE = [user(1, 'Anna Ivanova'), user(2, 'Boris Petrov')]

vi.mock('@tanstack/react-query', () => ({
  useQuery: (o: { queryKey: unknown[] }) => {
    const ok = (data: unknown) => ({ data, isLoading: false, isError: false, error: null, refetch: vi.fn() })
    switch (o.queryKey[0]) {
      case 'groups':
        return ok({ items: [{ id: 'g-ops', name: 'ops', display_name: 'Operators', description: null }] })
      case 'roles':
        return ok({ items: [] })
      case 'groupMembers':
        return ok({ items: [], next_cursor: null })
      case 'users': {
        const term = (o.queryKey[1] as { search?: string }).search?.toLowerCase() ?? ''
        api.applied = term
        return ok({ items: EVERYONE.filter((u) => u.display_name.toLowerCase().includes(term)), next_cursor: null })
      }
      case 'customRoles':
        return { ...ok({ roles: [] }), isSuccess: true }
      case 'roleGrants':
        return { ...ok({ roles: {}, grantable: {} }), isSuccess: true }
      default:
        return ok(undefined)
    }
  },
  useMutation: (o: { onError?: (e: unknown) => void }) => ({
    mutate: vi.fn(() => { if (api.saveRefused) o.onError?.({ status: 500 }) }),
    mutateAsync: vi.fn(), isPending: false, isError: false, error: null,
  }),
  useQueryClient: () => ({ invalidateQueries: vi.fn() }),
}))

vi.mock('@/api/useTenantScopedQueryKeys', () => ({
  useTenantScopedQueryKeys: vi.fn(() => ({
    admin: {
      groups: () => ['groups'],
      roleGrants: () => ['roleGrants'],
      customRoles: () => ['customRoles'],
      groupMembers: (id: string) => ['groupMembers', id],
      users: (f: unknown) => ['users', f],
      roles: () => ['roles'],
    },
  })),
}))

import GroupsPage from '../GroupsPage'
import { groupsMessages } from '../groupsMessages'

afterEach(() => {
  cleanup()
  vi.clearAllMocks()
  api.saveRefused = false
})

async function openMembers() {
  const u = userEvent.setup()
  renderWithAccess(React.createElement(GroupsPage))
  await u.click(screen.getByTestId('manage-members-g-ops'))
  const dialog = await screen.findByRole('dialog', { name: 'Manage group members' })
  return { u, dialog }
}

describe('T-5431 a refused create says so in the dialog', () => {
  it('the dialog stays open with a banner; opening it again shows none', async () => {
    api.saveRefused = true
    const u = userEvent.setup()
    renderWithAccess(React.createElement(GroupsPage))
    await u.click(screen.getByRole('button', { name: '+ New Group' }))
    const dialog = await screen.findByRole('dialog', { name: 'Create group' })
    await u.click(within(dialog).getByRole('button', { name: 'Save' }))
    expect(await within(dialog).findByTestId('dialog-error')).toBeInTheDocument()
    await u.click(within(dialog).getByRole('button', { name: 'Cancel' }))
    await waitFor(() => expect(screen.queryByRole('dialog')).toBeNull())
    await u.click(screen.getByRole('button', { name: '+ New Group' }))
    await screen.findByRole('dialog', { name: 'Create group' })
    expect(screen.queryByTestId('dialog-error')).toBeNull()
  })
})

describe('T-5431 the list of groups stands first', () => {
  it('the table is above the own roles and the roles-and-permissions cards', () => {
    renderWithAccess(React.createElement(GroupsPage))
    const table = screen.getByRole('table')
    for (const id of ['custom-roles-card', 'role-grant-card']) {
      expect(table.compareDocumentPosition(screen.getByTestId(id)) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy()
    }
  })
})

describe('T-5431 a member is removed from the group, not deleted', () => {
  it('ru and kk say "take out of the group"; "delete" stays for the group itself', () => {
    const { ru, kk, en } = groupsMessages
    expect([en.removeMember, ru.removeMember, kk.removeMember]).toEqual(['Remove', 'Убрать', 'Топтан шығару'])
    for (const text of [ru.lastAdminTitle, ru.lastAdminText, ru.removeAnyway]) expect(text).not.toMatch(/[Уу]дал/)
    for (const text of [kk.lastAdminTitle, kk.lastAdminText, kk.removeAnyway]) expect(text).not.toMatch(/жою|алып таста/i)
    expect(ru.deleteGroup).toBe('Удалить группу')
  })
})

describe('T-5431 one filled button', () => {
  it('"Manage members" is outlined in the row; "New group" is the filled button of the page', () => {
    renderWithAccess(React.createElement(GroupsPage))
    expect(screen.getByTestId('manage-members-g-ops')).toHaveClass('lf-btn--secondary')
    expect(screen.getByTestId('page-header-actions').querySelector('button')).toHaveClass('lf-btn--primary')
  })

  it('the role cards add no second filled button to the page', () => {
    renderWithAccess(React.createElement(GroupsPage))
    const filled = Array.from(document.querySelectorAll('.lf-btn--primary'))
    expect(filled.map((b) => b.textContent)).toEqual(['+ New Group'])
  })

  it('"New group" opens the shared dialog, whose Save is its filled button; Cancel closes it', async () => {
    const u = userEvent.setup()
    renderWithAccess(React.createElement(GroupsPage))
    await u.click(screen.getByRole('button', { name: '+ New Group' }))
    const dialog = await screen.findByRole('dialog', { name: 'Create group' })
    expect(within(dialog).getByLabelText('Name')).toHaveFocus()
    expect(within(dialog).getByLabelText('Display name')).toBeInTheDocument()
    expect(Array.from(dialog.querySelectorAll('.lf-btn--primary')).map((b) => b.textContent)).toEqual(['Save'])
    await u.click(within(dialog).getByRole('button', { name: 'Cancel' }))
    await waitFor(() => expect(screen.queryByRole('dialog')).toBeNull())
  })

  it('the members dialog has one filled button: "Add selected"', async () => {
    const { dialog } = await openMembers()
    const filled = Array.from(dialog.querySelectorAll('.lf-btn--primary'))
    expect(filled.map((b) => b.textContent)).toEqual(['Add selected (0)'])
  })
})

describe('T-5431 ticked people stay visible while searching', () => {
  it('a search that does not match a ticked person keeps them on the screen, ticked, and adds them', async () => {
    api.addMember.mockResolvedValue({ created: true })
    const { u, dialog } = await openMembers()
    await u.click(within(dialog).getByLabelText(/Anna Ivanova/))
    await u.type(within(dialog).getByRole('searchbox'), 'boris')
    await waitFor(() => expect(api.applied).toBe('boris'))
    expect(within(dialog).getByLabelText(/Anna Ivanova/)).toBeChecked()
    await u.click(within(dialog).getByLabelText('Select all shown'))
    await u.click(within(dialog).getByRole('button', { name: 'Add selected (2)' }))
    await waitFor(() => expect(api.addMember.mock.calls.map((c) => c[1])).toEqual(['u-1', 'u-2']))
  })

  it('a search with no match still shows the ticked person', async () => {
    const { u, dialog } = await openMembers()
    await u.click(within(dialog).getByLabelText(/Anna Ivanova/))
    await u.type(within(dialog).getByRole('searchbox'), 'zzz')
    await waitFor(() => expect(within(dialog).getByTestId('user-search-empty')).toBeInTheDocument())
    expect(api.applied).toBe('zzz')
    expect(within(dialog).getByLabelText(/Anna Ivanova/)).toBeChecked()
  })

  it('Enter in the search box adds nobody', async () => {
    const { u, dialog } = await openMembers()
    await u.click(within(dialog).getByLabelText(/Anna Ivanova/))
    await u.type(within(dialog).getByRole('searchbox'), 'ann{Enter}')
    expect(api.addMember).not.toHaveBeenCalled()
  })
})
