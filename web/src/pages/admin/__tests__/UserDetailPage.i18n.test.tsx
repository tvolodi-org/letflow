// @vitest-environment jsdom
/**
 * T-5192 (GUI audit F31, BP-TENANT-ADMIN-03): the user detail screen and its deactivate dialog speak the UI language.
 *
 * The read of 23 Dec 2026 found four English literals in the screen: they were the texts of the deactivate
 * dialog (`web/src/components/admin/users/DeactivateUserDialog.tsx`), so a ru or a kk administrator read English
 * in the dialog. Now the dialog reads the texts of the page's own catalog (`usersMessages.ts`) and the shared word
 * of the Cancel button from the glossary (`web/src/i18n/glossary.ts`).
 *
 * The test renders the screen in ru and in kk, opens the deactivate dialog and holds that none of the old English
 * texts is left on the screen. The English screen keeps its texts — that case is green before the change too.
 */
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, screen, within } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import { MemoryRouter } from 'react-router-dom'
import { afterEach, describe, expect, it, vi } from 'vitest'
import { renderWithAccess } from '@/auth/access/testing'
import { GLOSSARY } from '@/i18n/glossary'
import { useUiLocaleStore, type UiLocale } from '@/i18n/uiLocaleStore'
import { usersMessages } from '../usersMessages'
expect.extend(jestDomMatchers)

vi.mock('../UserCustomRolesLine', () => ({ default: () => null }))
vi.mock('react-router-dom', async () => {
  const actual = await vi.importActual<typeof import('react-router-dom')>('react-router-dom')
  return { ...actual, useNavigate: () => vi.fn(), useParams: () => ({ userId: 'u1' }) }
})

const user = { id: 'u1', username: 'ann', display_name: 'Ann', email: 'ann@x.io', status: 'active', auth_source: 'oidc', inserted_at: '', updated_at: '' }
const idle = { mutate: vi.fn(), isPending: false }
vi.mock('@/hooks/useAdminUsers', () => ({
  useAdminUser: () => ({ data: user, isLoading: false, isError: false, error: null, refetch: vi.fn() }),
  useAdminRoles: () => ({ data: { items: [] } }),
  useAdminGroups: () => ({ data: { items: [] } }),
  useUpdateAdminUser: () => idle,
  useDeactivateAdminUser: () => idle,
  useSendPasswordResetInstructions: () => idle,
  useCreateUserSignIn: () => ({ mutate: vi.fn(), reset: vi.fn(), isPending: false }),
}))

import UserDetailPage from '../UserDetailPage'

/** The English texts the screen and its deactivate dialog carried before T-5192 (GUI audit F31). */
const OLD_ENGLISH = ['Deactivate user', 'Deactivating', 'Reason (optional)', 'Cancel']

afterEach(cleanup)

/** Renders the screen in the language. */
function renderPage(locale: UiLocale) {
  useUiLocaleStore.getState().setLocaleTransient(locale)
  return renderWithAccess(
    <MemoryRouter>
      <UserDetailPage />
    </MemoryRouter>,
    'tenantAdmin',
  )
}

/** Nothing of the old English texts is left on the screen. */
function expectNoEnglish() {
  const text = document.body.textContent ?? ''
  for (const literal of OLD_ENGLISH) {
    expect(text, `the screen still shows the English text '${literal}'`).not.toContain(literal)
  }
  // The accessible name of the dialog is an attribute, not a text.
  expect(screen.queryByRole('dialog', { name: 'Deactivate user' })).toBeNull()
}

describe('T-5192 the user detail screen and its deactivate dialog speak the UI language', () => {
  it('ru: no English literal on the screen and in the deactivate dialog', async () => {
    const m = usersMessages.ru
    renderPage('ru')

    expectNoEnglish()

    // the deactivate dialog of the screen
    await userEvent.setup().click(screen.getByRole('button', { name: m.deactivate }))
    const dialog = await screen.findByRole('dialog', { name: m.deactivateTitle })
    expect(dialog).toBeInTheDocument()
    // the label of the reason field is the shared term of the glossary
    expect(screen.getByText(GLOSSARY['admin.reasonOptional'].ru)).toBeInTheDocument()
    // the sentence of the dialog carries the name of the user in bold
    expect(dialog.textContent).toContain(m.deactivateText.split('{name}')[0])
    // the shared word of the dialog comes from the glossary
    expect(within(dialog).getByRole('button', { name: GLOSSARY['action.cancel'].ru })).toBeInTheDocument()
    expectNoEnglish()
  })

  it('kk: same', async () => {
    const m = usersMessages.kk
    renderPage('kk')

    expectNoEnglish()

    await userEvent.setup().click(screen.getByRole('button', { name: m.deactivate }))
    const dialog = await screen.findByRole('dialog', { name: m.deactivateTitle })
    expect(dialog).toBeInTheDocument()
    expect(screen.getByText(GLOSSARY['admin.reasonOptional'].kk)).toBeInTheDocument()
    expect(dialog.textContent).toContain(m.deactivateText.split('{name}')[0])
    expect(within(dialog).getByRole('button', { name: GLOSSARY['action.cancel'].kk })).toBeInTheDocument()
    expectNoEnglish()
  })

  it('en: unchanged text', async () => {
    const m = usersMessages.en
    renderPage('en')

    await userEvent.setup().click(screen.getByRole('button', { name: m.deactivate }))
    const dialog = await screen.findByRole('dialog', { name: 'Deactivate user' })
    expect(dialog).toBeInTheDocument()
    expect(screen.getByText('Reason (optional)')).toBeInTheDocument()
    expect(within(dialog).getByRole('button', { name: 'Cancel' })).toBeInTheDocument()
    expect(within(dialog).getByRole('button', { name: 'Deactivate' })).toBeInTheDocument()
  })
})
