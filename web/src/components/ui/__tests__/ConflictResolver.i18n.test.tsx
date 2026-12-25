// @vitest-environment jsdom
/** T-5194 (GUI audit F31): the shared conflict resolver speaks the UI language: the English
 *  literals of the file (the read of 23 Dec 2026) now come from the catalogue of the shared
 *  refusal surfaces and from the glossary. */
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, render, screen } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import { afterEach, describe, expect, it } from 'vitest'
import { ConflictResolver } from '@/components/ui/ConflictResolver'
import { useUiLocaleStore, type UiLocale } from '@/i18n/uiLocaleStore'
expect.extend(jestDomMatchers)

/** The English texts the file carried before T-5194 (GUI audit F31). */
const OLD_ENGLISH = [
  'This record was updated by another user', 'Server version is older than local',
  'Choose how to resolve the conflict:', 'Refetch latest', 'Merge manually',
  'The server did not include a version stamp', 'Discard mine', 'Pick which side wins for each field',
  'Source', 'Server', 'Local (draft)', 'Cancel', 'Save merged', 'Discard your local changes?',
  'Your local draft will be removed', 'Discard', 'Keep draft',
]

const noop = (): void => undefined
afterEach(() => cleanup())

/** Renders the resolver in the language, as the small host of the shared component. */
function renderResolver(locale: UiLocale): void {
  useUiLocaleStore.getState().setLocaleTransient(locale)
  const props = { serverPayload: { name: 'A' }, localDraft: { name: 'B' }, conflictVersion: 'v7' }
  render(<ConflictResolver {...props} onRefetch={noop} onSaveMerged={noop} onDiscardConfirmed={noop} />)
}

/** Nothing of the old English texts is left on the screen. */
function expectNoEnglish(): void {
  const text = document.body.textContent ?? ''
  for (const literal of OLD_ENGLISH) {
    expect(text, `the resolver still shows the English text '${literal}'`).not.toContain(literal)
  }
}

/** The texts of the three surfaces, in the language of the case. */
function expectTexts(texts: string[]): void {
  const text = document.body.textContent ?? ''
  for (const t of texts) {
    expect(text, `the resolver does not show '${t}'`).toContain(t)
  }
}

/** Opens the merge panel and the confirm dialog: the two surfaces that carry the rest of the texts. */
async function openBothSurfaces(): Promise<void> {
  await userEvent.setup().click(screen.getByTestId('conflict-merge'))
  await userEvent.setup().click(screen.getByTestId('conflict-discard'))
}

describe('T-5194 the shared conflict resolver speaks the UI language', () => {
  it('ru: no English literal on the screen', async () => {
    renderResolver('ru')
    await openBothSurfaces()
    expectNoEnglish()
    expectTexts([
      'Эту запись изменил другой пользователь', 'Загрузить актуальную версию', 'Отбросить мои изменения',
      'Поле', 'Сохранить объединённое', 'Отмена', 'Отбросить ваши локальные изменения?', 'Оставить черновик',
    ])
  })

  it('kk: same', async () => {
    renderResolver('kk')
    await openBothSurfaces()
    expectNoEnglish()
    expectTexts([
      'Бұл жазбаны басқа пайдаланушы өзгертті', 'Соңғы нұсқаны жүктеу', 'Менің өзгерістерімді тастау',
      'Өріс', 'Біріктірілгенді сақтау', 'Болдырмау', 'Жергідегі өзгерістеріңіз тасталсын ба?', 'Жобаны қалдыру',
    ])
  })

  it('en: unchanged text', async () => {
    renderResolver('en')
    await openBothSurfaces()
    expectTexts([
      'This record was updated by another user', 'Refetch latest', 'Discard mine', 'Field', 'Source',
      'Server', 'Local (draft)', 'Save merged', 'Cancel', 'Discard your local changes?', 'Keep draft',
    ])
  })
})
