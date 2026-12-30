// @vitest-environment jsdom
/** T-5432: the Users list and the user detail use the shared header, fields and dialog (GUI audit of 29 Dec,
 *  company administration slice 2): one search box that acts on Enter and has a clear cross, the user name as text,
 *  one filled button, and the deactivate question in the shared dialog. */
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { cleanup, fireEvent, screen, waitFor, within } from '@testing-library/react'
import { MemoryRouter } from 'react-router-dom'
import { afterEach, describe, expect, it, vi } from 'vitest'
import { renderWithAccess } from '@/auth/access/testing'
import { UI_LOCALES, useUiLocaleStore } from '@/i18n/uiLocaleStore'
import { usersMessages } from '../usersMessages'
expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid-1', tenant_slug: 't', tenant_display_name: 'T', tenant_type: 'production' } }),
}))
vi.mock('react-router-dom', async () => {
  const actual = await vi.importActual<typeof import('react-router-dom')>('react-router-dom')
  return { ...actual, useNavigate: () => vi.fn(), useParams: () => ({ userId: 'u1' }) }
})
const api = vi.hoisted(() => ({ list: vi.fn(), create: vi.fn() }))
vi.mock('@/api/identity', () => ({
  usersApi: { list: api.list, create: api.create },
  rolesApi: { list: () => Promise.resolve({ items: [] }) },
}))
vi.mock('../UserCustomRolesLine', () => ({ default: () => null }))
const hooks = vi.hoisted(() => ({ deactivate: vi.fn() }))
vi.mock('@/hooks/useAdminUsers', () => {
  const user = { id: 'u1', username: 'ann.s', display_name: 'Ann', email: 'ann@x.io', status: 'active', auth_source: 'oidc', inserted_at: '', updated_at: '' }
  const idle = { mutate: vi.fn(), isPending: false, reset: vi.fn() }
  return {
    useAdminUser: () => ({ data: user, isLoading: false, isError: false, error: null, refetch: vi.fn() }),
    useAdminRoles: () => ({ data: { items: [] } }),
    useAdminGroups: () => ({ data: { items: [] } }),
    useUpdateAdminUser: () => idle,
    useDeactivateAdminUser: () => ({ mutate: hooks.deactivate, isPending: false }),
    useSendPasswordResetInstructions: () => idle,
    useCreateUserSignIn: () => idle,
  }
})

import UserDetailPage from '../UserDetailPage'
import UsersPage from '../UsersPage'

afterEach(() => {
  cleanup()
  vi.clearAllMocks()
  useUiLocaleStore.getState().setLocaleTransient('en')
})

function renderList() {
  api.list.mockResolvedValue({ items: [] })
  const qc = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  renderWithAccess(<QueryClientProvider client={qc}><MemoryRouter><UsersPage /></MemoryRouter></QueryClientProvider>, 'tenantAdmin')
}
const renderDetail = () => renderWithAccess(<MemoryRouter><UserDetailPage /></MemoryRouter>, 'tenantAdmin')
const filled = () => Array.from(document.querySelectorAll('.lf-btn--primary')).map((b) => b.textContent)

describe('T-5432 the Users list', () => {
  it.each(UI_LOCALES)('one search box: Enter searches and the cross clears it (%s)', async (locale) => {
    useUiLocaleStore.getState().setLocaleTransient(locale)
    renderList()
    const m = usersMessages[locale]
    const box = screen.getByRole('searchbox', { name: m.searchPlaceholder })
    expect(screen.queryByRole('button', { name: m.clearSearch })).toBeNull()
    fireEvent.change(box, { target: { value: 'ann' } })
    fireEvent.keyDown(box, { key: 'Enter' })
    await waitFor(() => expect(api.list).toHaveBeenLastCalledWith({ search: 'ann' }))
    fireEvent.click(screen.getByRole('button', { name: m.clearSearch }))
    expect(box).toHaveValue('')
    await waitFor(() => expect(api.list).toHaveBeenLastCalledWith({ search: undefined }))
  })

  it('has the shared page header and one filled button: Save of the open form', () => {
    renderList()
    const m = usersMessages.en
    expect(screen.getByTestId('page-header')).toHaveTextContent(m.title)
    expect(filled()).toEqual([m.newUser])
    fireEvent.click(screen.getByRole('button', { name: m.newUser }))
    expect(filled()).toEqual([m.createUser])
    for (const label of [m.username, m.displayName, m.email, m.password]) {
      expect(screen.getByLabelText(new RegExp(`^${label}`)).closest('.lf-field')).not.toBeNull()
    }
  })
})

describe('T-5432 a user without a user name and e-mail', () => {
  it.each(UI_LOCALES)('is named in words of the language (%s)', async (locale) => {
    useUiLocaleStore.getState().setLocaleTransient(locale)
    api.list.mockResolvedValue({ items: [{ id: 'u9', username: '', email: '', display_name: 'Ghost', status: 'active' }] })
    const qc = new QueryClient({ defaultOptions: { queries: { retry: false } } })
    renderWithAccess(<QueryClientProvider client={qc}><MemoryRouter><UsersPage /></MemoryRouter></QueryClientProvider>, 'tenantAdmin')
    expect((await screen.findAllByText(usersMessages[locale].noUsername)).length).toBeGreaterThan(0)
  })
})

describe('T-5432 the New user form names the field that is wrong', () => {
  const open = (locale: (typeof UI_LOCALES)[number]) => {
    useUiLocaleStore.getState().setLocaleTransient(locale)
    renderList()
    fireEvent.click(screen.getByRole('button', { name: usersMessages[locale].newUser }))
  }
  const box = (label: string) => screen.getByLabelText(new RegExp(`^${label}`)) as HTMLInputElement
  const errorOf = (label: string) => box(label).closest('.lf-field')?.querySelector('.lf-error')?.textContent ?? null

  it.each(UI_LOCALES)('an empty save marks the three required fields, sends nothing and keeps what was typed (%s)', (locale) => {
    open(locale)
    const m = usersMessages[locale]
    for (const label of [m.username, m.displayName, m.email]) expect(box(label)).toHaveAttribute('aria-required', 'true')
    expect(box(m.password)).not.toHaveAttribute('aria-required')
    fireEvent.change(box(m.displayName), { target: { value: 'Ann' } })
    fireEvent.click(screen.getByRole('button', { name: m.createUser }))
    expect(errorOf(m.username)).toBe(m.errorUsername)
    expect(errorOf(m.email)).toBe(m.errorEmail)
    expect(errorOf(m.displayName)).toBeNull()
    expect(box(m.displayName)).toHaveValue('Ann')
    expect(api.create).not.toHaveBeenCalled()
    fireEvent.change(box(m.username), { target: { value: 'ann' } })
    expect(errorOf(m.username)).toBeNull()
  })

  const fill = () => {
    const m = usersMessages.en
    for (const label of [m.username, m.displayName, m.email]) fireEvent.change(box(label), { target: { value: 'ann' } })
    fireEvent.click(screen.getByRole('button', { name: m.createUser }))
  }

  it("shows the server's 422 at the field it names", async () => {
    api.create.mockRejectedValue({ status: 422, message: 'validation failed', details: [{ field: 'email', constraint: 'max_length', message: 'too long' }] })
    open('en')
    fill()
    await waitFor(() => expect(errorOf(usersMessages.en.email)).toBe('No more than 255 characters.'))
    expect(errorOf(usersMessages.en.username)).toBeNull()
    expect(box(usersMessages.en.email)).toHaveValue('ann')
  })

  it('shows a taken username at its field, not as a changed record', async () => {
    api.create.mockRejectedValue({ status: 409, message: 'Conflict' })
    open('en')
    fill()
    await waitFor(() => expect(errorOf(usersMessages.en.username)).toBe(usersMessages.en.errorUsernameTaken))
    expect(screen.queryByTestId('admin-users-save-error')).toBeNull()
  })
})

describe('T-5432 the user detail', () => {
  it.each(UI_LOCALES)('shows the user name as text, not as a dead field (%s)', (locale) => {
    useUiLocaleStore.getState().setLocaleTransient(locale)
    renderDetail()
    const name = screen.getByTestId('admin-user-username')
    expect(name.tagName).not.toBe('INPUT')
    expect(name).toHaveTextContent('ann.s')
    // The person is the title, the user name stands below it, the whole record on one card.
    expect(screen.getByRole('heading', { level: 1 })).toHaveTextContent('Ann')
    expect(screen.getByTestId('page-header')).toContainElement(name)
    expect(screen.getByTestId('admin-user-detail-form').closest('.lf-card')).not.toBeNull()
    expect(filled()).toEqual([usersMessages[locale].save])
  })

  it('asks in the shared dialog, and Enter in the reason does not deactivate', () => {
    renderDetail()
    const m = usersMessages.en
    fireEvent.click(screen.getByRole('button', { name: m.deactivate }))
    const dialog = screen.getByRole('dialog', { name: m.deactivateTitle })
    expect(dialog).toHaveClass('lf-dialog')
    fireEvent.keyDown(within(dialog).getByRole('textbox'), { key: 'Enter' })
    expect(hooks.deactivate).not.toHaveBeenCalled()
    fireEvent.click(screen.getByTestId('deactivate-user-dialog-confirm'))
    expect(hooks.deactivate).toHaveBeenCalledTimes(1)
  })
})
