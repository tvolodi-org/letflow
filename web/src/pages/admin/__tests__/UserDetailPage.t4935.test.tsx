// @vitest-environment jsdom
/** T-4935: the browser robot must be able to drive the row BP-TENANT-ADMIN-06.
 *
 *  The status control of the user card carried a label that did not name it: the label wrapped
 *  the select, so a lookup by the label text read the option texts with it ("StatusACTIVEINACTIVE")
 *  and never resolved. The confirm button of the deactivate dialog carried the same text as the
 *  page's own Deactivate button and had no test id, so the robot clicked the button under the
 *  dialog. */
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, screen, within } from '@testing-library/react'
import { MemoryRouter } from 'react-router-dom'
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import { renderWithAccess } from '@/auth/access/testing'
import { UI_LOCALES, useUiLocaleStore } from '@/i18n/uiLocaleStore'
import { usersMessages } from '../usersMessages'
expect.extend(jestDomMatchers)

vi.mock('../UserCustomRolesLine', () => ({ default: () => null }))
vi.mock('react-router-dom', async () => {
  const actual = await vi.importActual<typeof import('react-router-dom')>('react-router-dom')
  return { ...actual, useNavigate: () => vi.fn(), useParams: () => ({ userId: 'u1' }) }
})

const user = { id: 'u1', username: 'ann', display_name: 'Ann', email: 'ann@x.io', status: 'active', auth_source: 'oidc', inserted_at: '', updated_at: '' }
const deactivateMutate = vi.fn()
const idle = { mutate: vi.fn(), isPending: false }
vi.mock('@/hooks/useAdminUsers', () => ({
  useAdminUser: () => ({ data: user, isLoading: false, isError: false, error: null, refetch: vi.fn() }),
  useAdminRoles: () => ({ data: { items: [] } }),
  useAdminGroups: () => ({ data: { items: [] } }),
  useUpdateAdminUser: () => idle,
  useDeactivateAdminUser: () => ({ mutate: deactivateMutate, isPending: false }),
  useSendPasswordResetInstructions: () => idle,
  useCreateUserSignIn: () => ({ mutate: vi.fn(), reset: vi.fn(), isPending: false }),
}))

import UserDetailPage from '../UserDetailPage'

beforeEach(() => {
  deactivateMutate.mockReset()
  useUiLocaleStore.getState().setLocaleTransient('en')
})
afterEach(cleanup)

describe('T-4935 the status control of the user card', () => {
  it.each(UI_LOCALES)('the select of the status is named by the label of the language (%s)', (locale) => {
    useUiLocaleStore.getState().setLocaleTransient(locale)
    renderWithAccess(<MemoryRouter><UserDetailPage /></MemoryRouter>, 'tenantAdmin')
    const select = screen.getByLabelText(usersMessages[locale].status) as HTMLSelectElement
    expect(select.tagName).toBe('SELECT')
    expect(select).toBe(screen.getByTestId('admin-user-status'))
  })

  it.each(UI_LOCALES)('the label of the status names the select on its own (%s)', (locale) => {
    useUiLocaleStore.getState().setLocaleTransient(locale)
    renderWithAccess(<MemoryRouter><UserDetailPage /></MemoryRouter>, 'tenantAdmin')
    const select = screen.getByTestId('admin-user-status') as HTMLSelectElement
    const label = select.labels?.[0]
    // The robot of the browser leg (Playwright) reads the TEXT of the label of the control, not
    // the accessible name: a label that wraps the select reads the option texts with it
    // ("StatusACTIVEINACTIVE"), so the lookup by the label never resolved.
    expect(label?.textContent).toBe(usersMessages[locale].status)
    expect(label?.getAttribute('for')).toBe(select.id)
    expect(select.id).not.toBe('')
  })
})

describe('T-4935 the confirm button of the deactivate dialog', () => {
  it('carries a test id of its own and is not the Deactivate button of the page', () => {
    renderWithAccess(<MemoryRouter><UserDetailPage /></MemoryRouter>, 'tenantAdmin')
    const opener = within(screen.getByTestId('admin-user-deactivate')).getByRole('button', { name: 'Deactivate' })
    fireEvent.click(opener)
    const confirm = screen.getByTestId('deactivate-user-dialog-confirm')
    expect(confirm).toBeInTheDocument()
    expect(confirm).not.toBe(opener)
    // Two buttons carry the text "Deactivate" now: the one of the page and the one of the dialog.
    expect(screen.getAllByRole('button', { name: 'Deactivate' })).toHaveLength(2)
  })

  it('deactivates the user when the confirm button of the dialog is pressed', () => {
    renderWithAccess(<MemoryRouter><UserDetailPage /></MemoryRouter>, 'tenantAdmin')
    fireEvent.click(within(screen.getByTestId('admin-user-deactivate')).getByRole('button', { name: 'Deactivate' }))
    fireEvent.click(screen.getByTestId('deactivate-user-dialog-confirm'))
    expect(deactivateMutate).toHaveBeenCalledTimes(1)
  })
})
