// @vitest-environment jsdom
/**
 * T-5193 (GUI audit F31, BP-DESIGNER-05): the group list of the solution-pack update speaks the
 * UI language.
 *
 * The read of 23 Dec 2026 found four English literals in the component (the two radio labels, the
 * heading of the attribution panel and the sentence under it). They were written straight into the
 * component, so a ru or a kk administrator read English. Now the component reads its texts from
 * the catalogue of the update screens (`solutionPackUpdateMessages.ts`).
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
import { UpdateReviewGroupList } from '../UpdateReviewGroupList'
import type { PackUpdateAppliedEntry, PackUpdateReviewEntry } from '@/api/solutionPacks'
expect.extend(jestDomMatchers)

/** The English texts the component carried before T-5193 (GUI audit F31). */
const OLD_ENGLISH = [
  'Unchanged',
  'Safe to update',
  'Your own change',
  'Changed on both sides',
  'Needs a decision',
  'Already resolved',
  'Keep ours',
  'Take theirs',
  'Resolution for',
  'Kept by',
  'Resolved by a previous decision',
  'Kept-as-is decisions',
  'None in this session.',
  'kept as-is by',
  // the fallbacks of the attribution (the English words the catalogue carries now)
  'unknown',
  'unknown time',
]

const ENTRIES: PackUpdateReviewEntry[] = [
  { artefact_type: 'process_definition', artefact_id: 'unchanged-proc', classification: 'unchanged', resolved: true },
  { artefact_type: 'process_definition', artefact_id: 'safe-proc', classification: 'safe_to_update', resolved: false },
  { artefact_type: 'process_definition', artefact_id: 'local-proc', classification: 'local_only', resolved: false },
  { artefact_type: 'process_definition', artefact_id: 'conflict-proc', classification: 'both_sides_conflict', resolved: false },
  { artefact_type: 'process_definition', artefact_id: 'resolved-proc', classification: 'both_sides_conflict', resolved: true },
]

const ATTRIBUTION = new Map([
  ['process_definition:resolved-proc', { resolvedBy: 'Ada', resolvedAt: '2026-01-02T03:04:05Z' }],
])

const APPLIED: PackUpdateAppliedEntry[] = [
  {
    artefact_type: 'process_definition',
    artefact_id: 'resolved-proc',
    classification: 'both_sides_conflict',
    action: 'left_unchanged',
  },
]

afterEach(() => {
  cleanup()
  vi.clearAllMocks()
})

/** The small host the shared component is rendered through. */
function renderList(
  locale: UiLocale,
  appliedEntries: PackUpdateAppliedEntry[] | null,
  attribution: Map<string, { resolvedBy: string; resolvedAt: string }> = ATTRIBUTION,
) {
  useUiLocaleStore.getState().setLocaleTransient(locale)
  return render(
    <EntitiesIntlProvider>
      <UpdateReviewGroupList
        entries={ENTRIES}
        resolutionChoices={new Map()}
        onChooseResolution={vi.fn()}
        attribution={attribution}
        appliedEntries={appliedEntries}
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

describe('T-5193 the group list of the pack update speaks the UI language', () => {
  it('ru: no English literal on the screen', () => {
    const m = solutionPackUpdateMessages.ru
    renderList('ru', APPLIED)

    expectNoEnglish()

    expect(screen.getByTestId('update-review-group-unchanged')).toHaveTextContent(`${m.groupUnchanged} (1)`)
    expect(screen.getByTestId('update-review-group-safe_to_update')).toHaveTextContent(`${m.groupSafeToUpdate} (1)`)
    expect(screen.getByTestId('update-review-group-local_only')).toHaveTextContent(`${m.groupLocalOnly} (1)`)
    expect(screen.getByTestId('update-review-group-both_sides_conflict')).toHaveTextContent(
      `${m.groupBothSidesConflict} (2)`,
    )
    expect(screen.getByTestId('update-review-conflict-needs-decision')).toHaveTextContent(
      fillSolutionPackUpdate(m.groupNeedsDecision, { count: 1 }),
    )
    expect(screen.getByTestId('update-review-conflict-already-resolved')).toHaveTextContent(
      fillSolutionPackUpdate(m.groupAlreadyResolved, { count: 1 }),
    )
    expect(screen.getByText(m.resolutionKeepOurs)).toBeInTheDocument()
    expect(screen.getByText(m.resolutionTakeTheirs)).toBeInTheDocument()
    expect(screen.getByRole('radiogroup')).toHaveAttribute(
      'aria-label',
      fillSolutionPackUpdate(m.resolutionAriaLabel, { artefactId: 'conflict-proc' }),
    )
    const attributionText = screen.getByTestId('update-review-resolved-attribution').textContent ?? ''
    expect(attributionText).toContain('Ada')
    expect(attributionText).not.toContain('{actor}')
    expect(attributionText).not.toContain('{at}')
    expect(screen.getByTestId('update-attribution-panel')).toHaveTextContent(m.attributionHeading)
    const entryText = screen.getByTestId('update-attribution-entry').textContent ?? ''
    expect(entryText).toContain('resolved-proc')
    expect(entryText).toContain('Ada')
    expect(entryText).not.toContain('{artefactId}')
  })

  it('kk: same', () => {
    const m = solutionPackUpdateMessages.kk
    renderList('kk', APPLIED)

    expectNoEnglish()

    expect(screen.getByTestId('update-review-group-unchanged')).toHaveTextContent(`${m.groupUnchanged} (1)`)
    expect(screen.getByTestId('update-review-group-both_sides_conflict')).toHaveTextContent(
      `${m.groupBothSidesConflict} (2)`,
    )
    expect(screen.getByText(m.resolutionKeepOurs)).toBeInTheDocument()
    expect(screen.getByText(m.resolutionTakeTheirs)).toBeInTheDocument()
    expect(screen.getByTestId('update-attribution-panel')).toHaveTextContent(m.attributionHeading)
  })

  it('en: unchanged text', () => {
    // The English words are asserted literally (not through the catalogue object the screen
    // renders): a change of the English text has to fail this test.
    renderList('en', APPLIED)

    expect(screen.getByTestId('update-review-group-unchanged')).toHaveTextContent('Unchanged (1)')
    expect(screen.getByTestId('update-review-group-safe_to_update')).toHaveTextContent('Safe to update (1)')
    expect(screen.getByTestId('update-review-group-local_only')).toHaveTextContent('Your own change (1)')
    expect(screen.getByTestId('update-review-group-both_sides_conflict')).toHaveTextContent(
      'Changed on both sides (2)',
    )
    expect(screen.getByTestId('update-review-conflict-needs-decision')).toHaveTextContent(
      'Needs a decision (1)',
    )
    expect(screen.getByTestId('update-review-conflict-already-resolved')).toHaveTextContent(
      'Already resolved (1)',
    )
    expect(screen.getByText('Keep ours')).toBeInTheDocument()
    expect(screen.getByText('Take theirs')).toBeInTheDocument()
    expect(screen.getByRole('radiogroup')).toHaveAttribute('aria-label', 'Resolution for conflict-proc')
    expect(screen.getByTestId('update-attribution-panel')).toHaveTextContent('Kept-as-is decisions')
    const entryText = screen.getByTestId('update-attribution-entry').textContent ?? ''
    expect(entryText).toContain('resolved-proc kept as-is by Ada at')
    expect(entryText).not.toContain('{artefactId}')
  })

  it('ru: the panel says that nothing was kept in this session', () => {
    const m = solutionPackUpdateMessages.ru
    renderList('ru', [])

    expect(screen.getByTestId('update-attribution-panel')).toHaveTextContent(m.attributionNone)
  })

  it('ru: a decision without attribution says so in the language', () => {
    const m = solutionPackUpdateMessages.ru
    // No attribution at all: the server does not return who decided and when, so the component
    // falls back to its own words (the "resolved by a previous decision" note, the unknown actor
    // and the unknown time).
    renderList('ru', APPLIED, new Map())

    expectNoEnglish()

    expect(screen.getByTestId('update-review-resolved-attribution-unavailable')).toHaveTextContent(
      m.attributionUnavailable,
    )
    const entryText = screen.getByTestId('update-attribution-entry').textContent ?? ''
    expect(entryText).toContain('resolved-proc')
    expect(entryText).toContain(m.attributionUnknownActor)
    expect(entryText).toContain(m.attributionUnknownTime)
  })

  it('kk: a decision without attribution says so in the language', () => {
    const m = solutionPackUpdateMessages.kk
    renderList('kk', APPLIED, new Map())

    expectNoEnglish()

    expect(screen.getByTestId('update-review-resolved-attribution-unavailable')).toHaveTextContent(
      m.attributionUnavailable,
    )
    const entryText = screen.getByTestId('update-attribution-entry').textContent ?? ''
    expect(entryText).toContain(m.attributionUnknownActor)
    expect(entryText).toContain(m.attributionUnknownTime)
  })
})
