// @vitest-environment jsdom
/**
 * T-5107 (GUI audit F31, BP-TENANT-ADMIN-08): the Groups screen speaks the UI language.
 *
 * The screen was half translated: the texts of T-1610 lived in the page's own catalog, the shared words
 * (Save, Cancel, Close, Delete, the group terms) come from the glossary, and everything else was an English
 * literal in the component — the column headers, the title, the create form, the members dialog and the
 * delete dialog. On a ru or a kk screen the administrator read English (the audit saw it at 2133 ru and
 * 390 kk).
 *
 * The test renders the screen in ru and in kk with a group, opens the members dialog and the delete dialog,
 * and holds that none of the old English texts is left on the screen and that the glossary words are there.
 * The English screen keeps its texts — that case is green before the change too.
 *
 * The mocked-useQuery pattern is the one of GroupsPage.t1610.test.tsx (a real QueryClientProvider hangs jsdom).
 */
import { describe, it, expect, vi, afterEach } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { screen, cleanup, waitFor, within } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import React from 'react'
import type { UseQueryResult } from '@tanstack/react-query'
import { TENANT_ADMIN_ROLE } from '@/auth/access'
import { renderWithAccess } from '@/auth/access/testing'
import { useUiLocaleStore, type UiLocale } from '@/i18n/uiLocaleStore'
import { GLOSSARY } from '@/i18n/glossary'
import { groupsMessages } from '../groupsMessages'
expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({
  useAuth: vi.fn(() => ({
    session: {
      token: 'tok',
      display_name: 'Admin',
      loginSource: null,
      tenant_slug: 'demo-corp',
      tenant_display_name: 'Acme',
      tenant_id: 'tid-1',
      tenant_type: 'production',
    },
  })),
}))

vi.mock('react-router-dom', async () => {
  const actual = await vi.importActual<typeof import('react-router-dom')>('react-router-dom')
  return { ...actual, useNavigate: vi.fn(() => vi.fn()) }
})

vi.mock('@/api/identity', () => ({
  groupsApi: {
    list: vi.fn(),
    members: vi.fn(),
    addMember: vi.fn(),
    removeMembers: vi.fn(),
    create: vi.fn(),
    delete: vi.fn(),
  },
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

type User = ReturnType<typeof userEvent.setup>

const ADMIN_GROUP = { id: 'g-admin', name: 'admins', display_name: 'Admins', description: null }
// A group without a name: the screen falls back to the "unnamed group" text, and that text is translated too.
const NAMELESS_GROUP = { id: '', name: '', display_name: '', description: null }
// T-5122: a plain group (no built-in role) keeps Delete; the delete dialog below is opened on it.
const PLAIN_GROUP = { id: 'g-plain', name: 'plain', display_name: 'Plain', description: null }
const ROLES = [
  { id: 'r1', name: TENANT_ADMIN_ROLE, kind: 'platform_role', group_id: 'g-admin', is_system: true, permissions: [] },
]

function install() {
  mockUseQuery.mockImplementation((o: unknown) => {
    const { queryKey } = o as { queryKey: unknown[] }
    const ok = (data: unknown) =>
      ({ data, isLoading: false, isError: false, error: null, refetch: vi.fn() }) as unknown as UseQueryResult
    switch (queryKey[0]) {
      case 'groups':
        return ok({ items: [ADMIN_GROUP, NAMELESS_GROUP, PLAIN_GROUP], total: 3 })
      case 'roles':
        return ok({ items: ROLES })
      case 'groupMembers':
        return ok({ items: [], next_cursor: null, count: 0 })
      case 'users':
        return ok({ items: [], next_cursor: null, total: 0 })
      default:
        return ok(undefined)
    }
  })
}

afterEach(() => {
  cleanup()
  vi.clearAllMocks()
})

/** The English texts the screen carried before T-5107 (GUI audit F31). */
const OLD_ENGLISH = [
  'Groups',
  'New Group',
  'Create group',
  'Manage members',
  'Current members',
  'No members in this group.',
  'Delete group',
  'Display name',
  'Description',
  'Actions',
  'Unnamed group',
]

/** Nothing of the old English texts is left on the screen, in any of its parts. */
function expectNoEnglish() {
  const text = document.body.textContent ?? ''
  for (const literal of OLD_ENGLISH) {
    expect(text, `the screen still shows the English text '${literal}'`).not.toContain(literal)
  }
  // The two accessible names of the dialogs are attributes, not text.
  expect(screen.queryByRole('dialog', { name: 'Manage group members' })).toBeNull()
  expect(screen.queryByRole('dialog', { name: 'Delete group?' })).toBeNull()
}

/** Renders the screen in the language. */
async function renderGroups(locale: UiLocale): Promise<User> {
  useUiLocaleStore.getState().setLocaleTransient(locale)
  install()
  renderWithAccess(React.createElement(GroupsPage))
  await waitFor(() => expect(screen.getAllByTestId('manage-members-g-admin').length).toBeGreaterThan(0))
  return userEvent.setup()
}

/** Opens the create form of the screen. */
async function openCreateForm(user: User, button: string, title: string) {
  await user.click(screen.getByRole('button', { name: button }))
  await screen.findByText(title)
}

/** Closes the create dialog with its Cancel. */
async function closeCreateForm(user: User, cancel: string, title: string) {
  await user.click(within(screen.getByRole('dialog', { name: title })).getByRole('button', { name: cancel }))
  await waitFor(() => expect(screen.queryByRole('dialog', { name: title })).toBeNull())
}

/** Opens the members dialog of the first group. */
async function openMembersDialog(user: User, dialogName: string) {
  await user.click(screen.getAllByTestId('manage-members-g-admin')[0])
  await screen.findByRole('dialog', { name: dialogName })
}

/** Closes the members dialog. */
async function closeMembersDialog(user: User, close: string, dialogName: string) {
  await user.click(screen.getByRole('button', { name: close }))
  await waitFor(() => expect(screen.queryByRole('dialog', { name: dialogName })).toBeNull())
}

/** Opens the delete dialog of the first group. */
async function openDeleteDialog(user: User, dialogName: string) {
  await user.click(screen.getAllByTestId('delete-group-g-plain')[0])
  await screen.findByRole('dialog', { name: dialogName })
}

describe('T-5107 the Groups screen speaks the UI language', () => {
  it('ru: no English literal on the Groups screen and its two dialogs', async () => {
    const m = groupsMessages.ru
    const user = await renderGroups('ru')

    // the defect of the audit: the screen was English on a ru screen.
    expectNoEnglish()

    // the screen itself
    expect(screen.getByRole('heading', { level: 1 })).toHaveTextContent(GLOSSARY['admin.groups'].ru)
    expect(screen.getByRole('columnheader', { name: m.nameHeader })).toBeInTheDocument()
    expect(screen.getByRole('columnheader', { name: m.displayNameHeader })).toBeInTheDocument()
    expect(screen.getByRole('columnheader', { name: m.descriptionHeader })).toBeInTheDocument()
    expect(screen.getByRole('columnheader', { name: m.actionsHeader })).toBeInTheDocument()
    // the group without a name
    expect(screen.getByText(m.unnamedGroup)).toBeInTheDocument()
    // the shared words of the screen
    expect(screen.getAllByRole('button', { name: GLOSSARY['action.delete'].ru }).length).toBeGreaterThan(0)
    // the row button has its own text: the title of the dialog does not fit the card of the row at 390 px
    const ruRowButton = screen.getAllByTestId('manage-members-g-admin')[0]
    expect(ruRowButton).toHaveTextContent(m.manageMembersButton)
    expect(ruRowButton).not.toHaveTextContent(m.manageMembers)

    // the create form
    await openCreateForm(user, m.newGroup, m.createGroup)
    expect(screen.getAllByText(m.fieldName).length).toBeGreaterThan(0)
    expect(screen.getAllByText(m.fieldDisplayName).length).toBeGreaterThan(0)
    expect(screen.getAllByText(m.fieldDescription).length).toBeGreaterThan(0)
    expect(screen.getByRole('button', { name: GLOSSARY['action.save'].ru })).toBeInTheDocument()
    expect(screen.getAllByRole('button', { name: GLOSSARY['action.cancel'].ru }).length).toBeGreaterThan(0)
    expectNoEnglish()

    await closeCreateForm(user, GLOSSARY['action.cancel'].ru, m.createGroup)

    // the members dialog
    await openMembersDialog(user, m.manageMembersLabel)
    expect(screen.getByText(m.currentMembers)).toBeInTheDocument()
    expect(screen.getByText(m.noMembers)).toBeInTheDocument()
    expect(screen.getByRole('button', { name: GLOSSARY['action.close'].ru })).toBeInTheDocument()
    expectNoEnglish()

    // the delete dialog
    await closeMembersDialog(user, GLOSSARY['action.close'].ru, m.manageMembersLabel)
    await openDeleteDialog(user, m.deleteGroupTitle)
    expect(screen.getByText(m.deleteGroupTitle)).toBeInTheDocument()
    expect(screen.getByText(m.deleteGroupText.replace('{name}', 'Plain'))).toBeInTheDocument()
    expect(screen.getByRole('button', { name: m.deleteGroup })).toBeInTheDocument()
    expectNoEnglish()
  })

  it('kk: same', async () => {
    const m = groupsMessages.kk
    const user = await renderGroups('kk')

    // the defect of the audit: the screen was English on a kk screen.
    expectNoEnglish()

    expect(screen.getByRole('heading', { level: 1 })).toHaveTextContent(GLOSSARY['admin.groups'].kk)
    expect(screen.getByRole('columnheader', { name: m.nameHeader })).toBeInTheDocument()
    expect(screen.getByRole('columnheader', { name: m.displayNameHeader })).toBeInTheDocument()
    expect(screen.getByRole('columnheader', { name: m.descriptionHeader })).toBeInTheDocument()
    expect(screen.getByRole('columnheader', { name: m.actionsHeader })).toBeInTheDocument()
    expect(screen.getByText(m.unnamedGroup)).toBeInTheDocument()
    expect(screen.getAllByRole('button', { name: GLOSSARY['action.delete'].kk }).length).toBeGreaterThan(0)
    // the row button has its own text: the title of the dialog does not fit the card of the row at 390 px
    const kkRowButton = screen.getAllByTestId('manage-members-g-admin')[0]
    expect(kkRowButton).toHaveTextContent(m.manageMembersButton)
    expect(kkRowButton).not.toHaveTextContent(m.manageMembers)

    await openCreateForm(user, m.newGroup, m.createGroup)
    expect(screen.getByRole('button', { name: GLOSSARY['action.save'].kk })).toBeInTheDocument()
    expectNoEnglish()

    await closeCreateForm(user, GLOSSARY['action.cancel'].kk, m.createGroup)
    await openMembersDialog(user, m.manageMembersLabel)
    expect(screen.getByText(m.currentMembers)).toBeInTheDocument()
    expect(screen.getByText(m.noMembers)).toBeInTheDocument()
    expect(screen.getByRole('button', { name: GLOSSARY['action.close'].kk })).toBeInTheDocument()
    expectNoEnglish()

    await closeMembersDialog(user, GLOSSARY['action.close'].kk, m.manageMembersLabel)
    await openDeleteDialog(user, m.deleteGroupTitle)
    expect(screen.getByText(m.deleteGroupTitle)).toBeInTheDocument()
    expect(screen.getByRole('button', { name: m.deleteGroup })).toBeInTheDocument()
    expectNoEnglish()
  })

  it('en: unchanged text', async () => {
    const user = await renderGroups('en')

    expect(screen.getByRole('heading', { level: 1 })).toHaveTextContent('Groups')
    expect(screen.getByRole('columnheader', { name: 'Name' })).toBeInTheDocument()
    expect(screen.getByRole('columnheader', { name: 'Display name' })).toBeInTheDocument()
    expect(screen.getByRole('columnheader', { name: 'Description' })).toBeInTheDocument()
    expect(screen.getByRole('columnheader', { name: 'Actions' })).toBeInTheDocument()
    expect(screen.getByText('Unnamed group')).toBeInTheDocument()
    expect(screen.getByText('+ New Group')).toBeInTheDocument()
    expect(screen.getAllByRole('button', { name: 'Delete' }).length).toBeGreaterThan(0)

    await openCreateForm(user, '+ New Group', 'Create group')
    expect(screen.getAllByText('Name').length).toBeGreaterThan(0)
    expect(screen.getAllByText('Display name').length).toBeGreaterThan(0)
    expect(screen.getAllByText('Description').length).toBeGreaterThan(0)
    expect(screen.getByRole('button', { name: 'Save' })).toBeInTheDocument()
    expect(screen.getAllByRole('button', { name: 'Cancel' }).length).toBeGreaterThan(0)

    await closeCreateForm(user, 'Cancel', 'Create group')
    await openMembersDialog(user, 'Manage group members')
    expect(screen.getAllByText('Manage members').length).toBeGreaterThan(0)
    expect(screen.getByText('Current members')).toBeInTheDocument()
    expect(screen.getByText('No members in this group.')).toBeInTheDocument()
    expect(screen.getByRole('button', { name: 'Close' })).toBeInTheDocument()

    await closeMembersDialog(user, 'Close', 'Manage group members')
    await openDeleteDialog(user, 'Delete group?')
    expect(screen.getByText('Delete group?')).toBeInTheDocument()
    expect(screen.getByText('Delete Plain only if it is empty. This action cannot be undone.')).toBeInTheDocument()
    expect(screen.getByRole('button', { name: 'Delete group' })).toBeInTheDocument()
  })
})
