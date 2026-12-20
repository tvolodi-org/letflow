// @vitest-environment jsdom
/** T-4821 (tenant-defined roles 3/3): the "Custom roles" card — list, create, edit (full list), delete with and
 *  without bound groups, and one readable text per refusal code of the API. */
import { describe, it, expect, vi, afterEach, beforeEach } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { render, screen, cleanup, fireEvent, waitFor, within } from '@testing-library/react'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
expect.extend(jestDomMatchers)

const list = vi.fn()
const grantable = vi.fn()
const create = vi.fn()
const update = vi.fn()
const remove = vi.fn()
vi.mock('@/api/customRoles', () => ({
  customRolesApi: {
    list: () => list(),
    grantable: () => grantable(),
    create: (n: string, p: string[]) => create(n, p),
    update: (n: string, p: string[]) => update(n, p),
    remove: (n: string, u: boolean) => remove(n, u),
  },
}))
vi.mock('@/api/useTenantScopedQueryKeys', () => ({
  useTenantScopedQueryKeys: () => ({ admin: { customRoles: () => ['custom-roles'], roles: () => ['roles'] } }),
}))

import CustomRolesCard from '../CustomRolesCard'

const refusal = (status: number, detail: string, extra: Record<string, unknown> = {}) => ({
  status, message: detail, code: String(status), details: { detail, ...extra },
})

function renderCard() {
  const qc = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  return render(<QueryClientProvider client={qc}><CustomRolesCard /></QueryClientProvider>)
}

describe('CustomRolesCard', () => {
  beforeEach(() => {
    for (const f of [list, grantable, create, update, remove]) f.mockReset()
    list.mockResolvedValue({ roles: [{ name: 'HR clerk', permissions: ['HrAccess'], bound_groups: 0 }] })
    grantable.mockResolvedValue({
      grantable: [{ id: 'HrAccess', module: 'hr' }, { id: 'AssetsRead', module: 'assets' }],
    })
  })
  afterEach(cleanup)

  it('lists the roles with readable permission labels and the group count, and says the HR scope in one line', async () => {
    renderCard()
    expect(await screen.findByTestId('custom-role-HR clerk')).toHaveTextContent('Work with HR')
    expect(screen.getByTestId('custom-role-HR clerk')).toHaveTextContent('0 group(s)')
    expect(screen.getByTestId('custom-roles-hr-scope')).toHaveTextContent('every member of the groups bound to it')
  })

  it('creates a role: name + ticked boxes grouped by module, with the "exactly these permissions" line', async () => {
    create.mockResolvedValue({ name: 'Clerk 2', permissions: ['HrAccess'], bound_groups: 0 })
    renderCard()
    fireEvent.click(await screen.findByTestId('custom-role-new'))
    expect(screen.getByTestId('custom-role-exactly')).toHaveTextContent('exactly these permissions and nothing else')
    expect(within(screen.getByTestId('custom-role-module-hr')).getByTestId('custom-grant-HrAccess')).toBeInTheDocument()
    expect(within(screen.getByTestId('custom-role-module-assets')).getByTestId('custom-grant-AssetsRead')).toBeInTheDocument()
    expect(screen.getByTestId('custom-role-save')).toBeDisabled()
    fireEvent.change(screen.getByTestId('custom-role-name'), { target: { value: ' Clerk 2 ' } })
    fireEvent.click(screen.getByTestId('custom-grant-HrAccess'))
    fireEvent.click(screen.getByTestId('custom-role-save'))
    await waitFor(() => expect(create).toHaveBeenCalledWith('Clerk 2', ['HrAccess']))
    expect(await screen.findByText('Saved.')).toBeInTheDocument()
  })

  it('edits the permissions and sends the FULL list', async () => {
    update.mockResolvedValue({})
    renderCard()
    fireEvent.click(await screen.findByTestId('custom-role-edit-HR clerk'))
    expect(screen.getByTestId('custom-grant-HrAccess')).toBeChecked()
    fireEvent.click(screen.getByTestId('custom-grant-AssetsRead'))
    fireEvent.click(screen.getByTestId('custom-role-save'))
    await waitFor(() => expect(update).toHaveBeenCalledWith('HR clerk', ['HrAccess', 'AssetsRead']))
  })

  it.each([
    [409, 'name_in_use', {}, 'already exists'],
    [422, 'name_is_a_built_in_role', {}, 'built-in role'],
    [422, 'invalid_role_name', {}, 'name is not valid'],
    [422, 'invalid_permissions', {}, 'list of permissions is not valid'],
    [422, 'permission_not_grantable', { permissions: ['HrAccess', 'Odd'] }, 'Work with HR: employee cards, orders and time sheets, Odd'],
  ])('shows a readable text for %s %s', async (status, detail, extra, text) => {
    create.mockRejectedValue(refusal(status as number, detail as string, extra as Record<string, unknown>))
    renderCard()
    fireEvent.click(await screen.findByTestId('custom-role-new'))
    fireEvent.change(screen.getByTestId('custom-role-name'), { target: { value: 'X' } })
    fireEvent.click(screen.getByTestId('custom-role-save'))
    expect(await screen.findByText(new RegExp(text))).toBeInTheDocument()
    expect(screen.getByTestId('custom-role-form')).toBeInTheDocument()
  })

  it('deletes a role bound to nobody with one confirmation (no unbind)', async () => {
    remove.mockResolvedValue({})
    renderCard()
    fireEvent.click(await screen.findByTestId('custom-role-delete-HR clerk'))
    expect(screen.getByText(/Nobody will hold it any more/)).toBeInTheDocument()
    fireEvent.click(within(screen.getByRole('dialog')).getByRole('button', { name: 'Delete' }))
    await waitFor(() => expect(remove).toHaveBeenCalledWith('HR clerk', false))
  })

  it('a role with bound groups offers "Unbind and delete" and sends unbind=true', async () => {
    list.mockResolvedValue({ roles: [{ name: 'HR clerk', permissions: ['HrAccess'], bound_groups: 2 }] })
    remove.mockResolvedValue({})
    renderCard()
    fireEvent.click(await screen.findByTestId('custom-role-delete-HR clerk'))
    expect(screen.getByText(/bound to 2 group\(s\)/)).toBeInTheDocument()
    fireEvent.click(screen.getByRole('button', { name: 'Unbind and delete' }))
    await waitFor(() => expect(remove).toHaveBeenCalledWith('HR clerk', true))
  })

  it('shows the bound refusal text when the server answers custom_role_in_use', async () => {
    remove.mockRejectedValue(refusal(409, 'custom_role_in_use'))
    renderCard()
    fireEvent.click(await screen.findByTestId('custom-role-delete-HR clerk'))
    fireEvent.click(within(screen.getByRole('dialog')).getByRole('button', { name: 'Delete' }))
    expect(await screen.findByText('The role is bound to a group. Unbind it first.')).toBeInTheDocument()
  })

  it('load error shows a banner with a retry', async () => {
    list.mockRejectedValueOnce(refusal(500, 'x'))
    renderCard()
    expect(await screen.findByText('Could not load the custom roles.')).toBeInTheDocument()
    list.mockResolvedValue({ roles: [] })
    fireEvent.click(screen.getByRole('button', { name: 'Retry' }))
    expect(await screen.findByTestId('custom-roles-empty')).toBeInTheDocument()
  })
})
