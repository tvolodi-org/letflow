// @vitest-environment jsdom
/**
 * T-5194 (GUI audit F31): the shared JSON diff view speaks the UI language.
 *
 * The read of 23 Dec 2026 found four English literals in the file: the three column headers and the
 * text of the empty state. They were written straight into the component, so a ru or a kk
 * administrator read English. Now the columns and the empty state come from the catalogue of the
 * shared components (`web/src/components/ui/uiMessages.ts`) and the header of the column of fields
 * from the glossary (`web/src/i18n/glossary.ts`).
 */
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, render, screen } from '@testing-library/react'
import { afterEach, describe, expect, it } from 'vitest'
import { JsonDiffView } from '@/components/ui/JsonDiffView'
import { useUiLocaleStore, type UiLocale } from '@/i18n/uiLocaleStore'
expect.extend(jestDomMatchers)

/** The English texts the file carried before T-5194 (GUI audit F31). */
const OLD_ENGLISH = ['Field', 'Before', 'After', 'No structured field changes for this entry.']

afterEach(() => {
  cleanup()
})

/** Renders the view in the language, as the small host of the shared component. */
function renderDiff(locale: UiLocale, empty = false) {
  useUiLocaleStore.getState().setLocaleTransient(locale)
  return render(
    <JsonDiffView
      before={empty ? {} : { name: 'Warehouse A', capacity: 120 }}
      after={empty ? {} : { name: 'Warehouse A1', capacity: 150 }}
    />,
  )
}

/** Nothing of the old English texts is left on the screen. */
function expectNoEnglish() {
  const text = document.body.textContent ?? ''
  for (const literal of OLD_ENGLISH) {
    expect(text, `the diff view still shows the English text '${literal}'`).not.toContain(literal)
  }
}

describe('T-5194 the shared JSON diff view speaks the UI language', () => {
  it('ru: no English literal on the screen', () => {
    renderDiff('ru')
    expectNoEnglish()

    expect(screen.getByRole('columnheader', { name: 'Поле' })).toBeInTheDocument()
    expect(screen.getByRole('columnheader', { name: 'До' })).toBeInTheDocument()
    expect(screen.getByRole('columnheader', { name: 'После' })).toBeInTheDocument()

    // the empty state of the view
    renderDiff('ru', true)
    expect(screen.getByText('Для этой записи нет структурных изменений полей.')).toBeInTheDocument()
    expectNoEnglish()
  })

  it('kk: same', () => {
    renderDiff('kk')
    expectNoEnglish()

    expect(screen.getByRole('columnheader', { name: 'Өріс' })).toBeInTheDocument()
    expect(screen.getByRole('columnheader', { name: 'Бұрынғы' })).toBeInTheDocument()
    expect(screen.getByRole('columnheader', { name: 'Кейінгі' })).toBeInTheDocument()

    renderDiff('kk', true)
    expect(screen.getByText('Бұл жазбада өрістердің құрылымдық өзгерісі жоқ.')).toBeInTheDocument()
    expectNoEnglish()
  })

  it('en: unchanged text', () => {
    renderDiff('en')

    expect(screen.getByRole('columnheader', { name: 'Field' })).toBeInTheDocument()
    expect(screen.getByRole('columnheader', { name: 'Before' })).toBeInTheDocument()
    expect(screen.getByRole('columnheader', { name: 'After' })).toBeInTheDocument()

    renderDiff('en', true)
    expect(screen.getByText('No structured field changes for this entry.')).toBeInTheDocument()
  })
})
