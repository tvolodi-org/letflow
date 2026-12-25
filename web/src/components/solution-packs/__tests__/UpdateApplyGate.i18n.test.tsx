// @vitest-environment jsdom
/**
 * T-5193 (GUI audit F31, BP-DESIGNER-05): the apply gate of the solution-pack update speaks the UI
 * language.
 *
 * The read of 23 Dec 2026 found one English literal in the component (the text of the Apply
 * button). It was written straight into the component, so a ru or a kk administrator read English.
 * Now the component reads its texts from the catalogue of the update screens
 * (`solutionPackUpdateMessages.ts`).
 */
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, render, screen } from '@testing-library/react'
import { afterEach, describe, expect, it, vi } from 'vitest'
import { EntitiesIntlProvider } from '@/i18n/EntitiesIntlProvider'
import { useUiLocaleStore, type UiLocale } from '@/i18n/uiLocaleStore'
import {
  fillSolutionPackUpdate,
  solutionPackUpdateMessages,
} from '@/pages/solution-packs/solutionPackUpdateMessages'
import { UpdateApplyGate } from '../UpdateApplyGate'
expect.extend(jestDomMatchers)

/** The English texts the component carried before T-5193 (GUI audit F31). */
const OLD_ENGLISH = [
  'Apply update',
  'artefact still needs a decision',
  'artefacts still need a decision',
  'Update blocked —',
]

afterEach(() => {
  cleanup()
  vi.clearAllMocks()
})

/** The small host the shared component is rendered through. */
function renderGate(locale: UiLocale, unresolvedCount: number, blocked: boolean) {
  useUiLocaleStore.getState().setLocaleTransient(locale)
  return render(
    <EntitiesIntlProvider>
      <UpdateApplyGate
        hasUnresolvedConflicts={unresolvedCount > 0}
        unresolvedCount={unresolvedCount}
        onApply={vi.fn()}
        applyState="idle"
        blockedDetail={
          blocked ? { artefactType: 'process_definition', artefactId: 'adapted-proc' } : null
        }
      />
    </EntitiesIntlProvider>,
  )
}

/** Nothing of the old English texts is left on the screen. */
function expectNoEnglish() {
  const text = document.body.textContent ?? ''
  for (const literal of OLD_ENGLISH) {
    expect(text, `the screen still shows the English text '${literal}'`).not.toContain(literal)
  }
}

describe('T-5193 the apply gate of the pack update speaks the UI language', () => {
  it('ru: no English literal on the screen', () => {
    const m = solutionPackUpdateMessages.ru
    renderGate('ru', 1, true)

    expectNoEnglish()

    expect(screen.getByRole('button', { name: m.applyAction })).toBeInTheDocument()
    expect(screen.getByTestId('update-apply-unresolved-hint')).toHaveTextContent(
      fillSolutionPackUpdate(m.applyUnresolvedOne, { count: 1 }),
    )
    expect(screen.getByTestId('update-apply-blocked-banner')).toHaveTextContent(
      fillSolutionPackUpdate(m.applyBlocked, {
        artefactType: 'process_definition',
        artefactId: 'adapted-proc',
      }),
    )
  })

  it('kk: same', () => {
    const m = solutionPackUpdateMessages.kk
    renderGate('kk', 3, true)

    expectNoEnglish()

    expect(screen.getByRole('button', { name: m.applyAction })).toBeInTheDocument()
    expect(screen.getByTestId('update-apply-unresolved-hint')).toHaveTextContent(
      fillSolutionPackUpdate(m.applyUnresolvedOther, { count: 3 }),
    )
    expect(screen.getByTestId('update-apply-blocked-banner')).toHaveTextContent(
      fillSolutionPackUpdate(m.applyBlocked, {
        artefactType: 'process_definition',
        artefactId: 'adapted-proc',
      }),
    )
  })

  it('en: unchanged text', () => {
    // The English words are asserted literally (not through the catalogue object the screen
    // renders): a change of the English text has to fail this test.
    renderGate('en', 1, true)

    expect(screen.getByRole('button', { name: 'Apply update' })).toBeInTheDocument()
    expect(screen.getByTestId('update-apply-unresolved-hint')).toHaveTextContent(
      '1 artefact still needs a decision before this update can be applied.',
    )
    expect(screen.getByTestId('update-apply-blocked-banner')).toHaveTextContent(
      'Update blocked — process_definition adapted-proc still needs a decision.',
    )
  })

  it('en: the plural of the unresolved hint is the English plural', () => {
    // The component picks the key by the count, so the English plural needs a case of its own:
    // the ru and kk texts are number-neutral and cannot tell the two keys apart.
    renderGate('en', 2, false)

    expect(screen.getByTestId('update-apply-unresolved-hint')).toHaveTextContent(
      '2 artefacts still need a decision before this update can be applied.',
    )
  })
})
