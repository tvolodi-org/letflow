// @vitest-environment jsdom
/**
 * T-5192 (GUI audit F31, BP-TENANT-ADMIN-03): the deactivate dialog of the user detail screen speaks the UI language.
 *
 * The dialog is a component of its own, so it has a test of its own: the four English literals it carried
 * (the title, the busy text, the label of the reason field and the Cancel button) are gone in ru and in kk.
 * The words it shares with the other screens (the Cancel button and the optional reason) come from the
 * glossary (`web/src/i18n/glossary.ts`); the texts of the screen come from `usersMessages.ts`.
 */
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, render, screen, within } from '@testing-library/react'
import { afterEach, describe, expect, it } from 'vitest'
import { GLOSSARY } from '@/i18n/glossary'
import { useUiLocaleStore, type UiLocale } from '@/i18n/uiLocaleStore'
import { usersMessages } from '@/pages/admin/usersMessages'
import { DeactivateUserDialog } from '../DeactivateUserDialog'

expect.extend(jestDomMatchers)

afterEach(cleanup)

/** The English texts the dialog carried before T-5192 (GUI audit F31). */
const OLD_ENGLISH = ['Deactivate user', 'Deactivating', 'Reason (optional)', 'Cancel']

/** Renders the dialog in the language: the normal state and the busy state (the busy text shows there). */
function renderDialog(locale: UiLocale) {
  useUiLocaleStore.getState().setLocaleTransient(locale)
  const messages = usersMessages[locale]
  const props = {
    open: true,
    displayName: 'Ada',
    isSubmitting: false,
    messages,
    onCancel: () => {},
    onConfirm: () => {},
  }
  const { rerender } = render(<DeactivateUserDialog {...props} />)
  const normal = document.body.textContent ?? ''
  rerender(<DeactivateUserDialog {...props} isSubmitting />)
  const busy = document.body.textContent ?? ''
  return { messages, normal, busy }
}

/** None of the old English texts is left in the text of the dialog. */
function expectNoEnglish(text: string) {
  for (const literal of OLD_ENGLISH) {
    expect(text, `the dialog still shows the English text '${literal}'`).not.toContain(literal)
  }
}

describe('T-5192 the deactivate dialog speaks the UI language', () => {
  it('ru: no English literal in the dialog', () => {
    const { messages, normal, busy } = renderDialog('ru')

    expectNoEnglish(normal)
    expectNoEnglish(busy)

    const dialog = screen.getByRole('dialog', { name: messages.deactivateTitle })
    expect(dialog).toBeInTheDocument()
    // the words the dialog shares with the other screens come from the glossary
    expect(within(dialog).getByText(GLOSSARY['admin.reasonOptional'].ru)).toBeInTheDocument()
    expect(within(dialog).getByRole('button', { name: GLOSSARY['action.cancel'].ru })).toBeInTheDocument()
  })

  it('kk: same', () => {
    const { messages, normal, busy } = renderDialog('kk')

    expectNoEnglish(normal)
    expectNoEnglish(busy)

    const dialog = screen.getByRole('dialog', { name: messages.deactivateTitle })
    expect(dialog).toBeInTheDocument()
    expect(within(dialog).getByText(GLOSSARY['admin.reasonOptional'].kk)).toBeInTheDocument()
    expect(within(dialog).getByRole('button', { name: GLOSSARY['action.cancel'].kk })).toBeInTheDocument()
  })

  it('en: unchanged text', () => {
    const { normal, busy } = renderDialog('en')

    expect(normal).toContain('Deactivate user')
    expect(normal).toContain('Reason (optional)')
    expect(normal).toContain('Cancel')
    // the busy text of the confirm button
    expect(busy).toContain('Deactivating...')
    expect(screen.getByRole('button', { name: 'Cancel' })).toBeInTheDocument()
  })
})
