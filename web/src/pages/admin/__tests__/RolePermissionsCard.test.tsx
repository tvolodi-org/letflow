// @vitest-environment jsdom
/** T-4555 (owner D-276 point 1) W1: the "Roles and permissions" card — the role picker, the per-permission boxes and
 *  the full-list save of ONE role. */
import { describe, it, expect, vi, afterEach, beforeEach } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { render, screen, cleanup, fireEvent, waitFor } from '@testing-library/react'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
expect.extend(jestDomMatchers)

const get = vi.fn()
const put = vi.fn()
vi.mock('@/api/roleGrants', () => ({
  roleGrantsApi: { get: () => get(), putRole: (role: string, permissions: string[]) => put(role, permissions) },
}))
vi.mock('@/api/useTenantScopedQueryKeys', () => ({
  useTenantScopedQueryKeys: () => ({ admin: { roleGrants: () => ['role-grants'] } }),
}))

import RolePermissionsCard from '../RolePermissionsCard'
import { STOREKEEPER_ROLE, TASK_WORKER_ROLE } from '@/auth/access'

function renderCard() {
  const qc = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  return render(
    <QueryClientProvider client={qc}>
      <RolePermissionsCard />
    </QueryClientProvider>,
  )
}

const body = (roles: Record<string, string[]>) => ({
  roles,
  grantable: {
    [STOREKEEPER_ROLE]: ['AssetsRead', 'AssetsPost'],
    [TASK_WORKER_ROLE]: ['HrAccess'],
  },
})

describe('RolePermissionsCard', () => {
  beforeEach(() => {
    get.mockReset()
    put.mockReset()
  })
  afterEach(cleanup)

  it('shows the stored grants of the picked role and saves the FULL list of that role', async () => {
    get.mockResolvedValue(body({ [STOREKEEPER_ROLE]: ['AssetsRead'] }))
    put.mockResolvedValue(body({ [STOREKEEPER_ROLE]: ['AssetsRead', 'AssetsPost'] }))
    renderCard()
    const read = await screen.findByTestId('grant-AssetsRead')
    const post = screen.getByTestId('grant-AssetsPost')
    expect(read).toBeChecked()
    expect(post).not.toBeChecked()
    expect(screen.getByRole('button', { name: 'Save' })).toBeDisabled()

    fireEvent.click(post)
    fireEvent.click(screen.getByRole('button', { name: 'Save' }))
    await waitFor(() => expect(put).toHaveBeenCalledWith(STOREKEEPER_ROLE, ['AssetsRead', 'AssetsPost']))
    expect(await screen.findByText('Saved.')).toBeInTheDocument()
  })

  it('picks another role: the HR permission of the storekeeper role is not the one of the task worker role', async () => {
    get.mockResolvedValue(body({ [STOREKEEPER_ROLE]: ['AssetsRead'], [TASK_WORKER_ROLE]: ['HrAccess'] }))
    put.mockResolvedValue(body({ [TASK_WORKER_ROLE]: ['HrAccess'] }))
    renderCard()
    await screen.findByTestId('grant-AssetsRead')
    expect(screen.queryByTestId('grant-HrAccess')).not.toBeInTheDocument()

    fireEvent.change(screen.getByRole('combobox'), { target: { value: TASK_WORKER_ROLE } })
    const hr = await screen.findByTestId('grant-HrAccess')
    expect(hr).toBeChecked()

    fireEvent.click(hr)
    fireEvent.click(screen.getByRole('button', { name: 'Save' }))
    await waitFor(() => expect(put).toHaveBeenCalledWith(TASK_WORKER_ROLE, []))
  })

  it('a load error shows a banner with retry', async () => {
    get.mockRejectedValueOnce(new Error('boom'))
    renderCard()
    expect(await screen.findByText('Could not load the role permissions.')).toBeInTheDocument()
    expect(screen.getByRole('button', { name: 'Retry' })).toBeInTheDocument()
  })

  it('a save error is shown and the draft stays', async () => {
    get.mockResolvedValue(body({ [STOREKEEPER_ROLE]: [] }))
    put.mockRejectedValue(new Error('x'))
    renderCard()
    fireEvent.click(await screen.findByTestId('grant-AssetsRead'))
    fireEvent.click(screen.getByRole('button', { name: 'Save' }))
    expect(await screen.findByText('Could not save. Nothing was changed.')).toBeInTheDocument()
    expect(screen.getByTestId('grant-AssetsRead')).toBeChecked()
  })

  it('the disabled Save button says why: the form hint names the unsaved changes', async () => {
    get.mockResolvedValue(body({ [STOREKEEPER_ROLE]: ['AssetsRead'] }))
    renderCard()
    await screen.findByTestId('grant-AssetsRead')

    // The button is disabled until a permission is ticked, and the hint says so in words.
    expect(screen.getByRole('button', { name: 'Save' })).toBeDisabled()
    expect(screen.getByText('No unsaved changes')).toBeInTheDocument()

    fireEvent.click(screen.getByTestId('grant-AssetsPost'))
    expect(screen.getByText('Unsaved changes')).toBeInTheDocument()
    expect(screen.getByRole('button', { name: 'Save' })).not.toBeDisabled()
  })

  it('the permission boxes are one named group', async () => {
    get.mockResolvedValue(body({ [STOREKEEPER_ROLE]: ['AssetsRead'] }))
    renderCard()
    await screen.findByTestId('grant-AssetsRead')
    const group = screen.getByRole('group', { name: 'Permission' })
    expect(group).toBeInTheDocument()
    expect(group).toContainElement(screen.getByTestId('grant-AssetsRead'))
  })

  // The owner's question of 15 Dec 2026: the grant is per ROLE, so the card must say in one plain line
  // that every user who holds the role gets it -- the built-in roles have many holders.
  it('the HR row says in one plain line that the grant reaches every holder of the role', async () => {
    get.mockResolvedValue(body({ [STOREKEEPER_ROLE]: ['AssetsRead'], [TASK_WORKER_ROLE]: ['HrAccess'] }))
    renderCard()
    await screen.findByTestId('grant-AssetsRead')
    fireEvent.change(screen.getByRole('combobox'), { target: { value: TASK_WORKER_ROLE } })

    const note = await screen.findByTestId('grant-note-HrAccess')
    expect(note).toHaveTextContent('Every user who holds this role gets it')
  })
})
