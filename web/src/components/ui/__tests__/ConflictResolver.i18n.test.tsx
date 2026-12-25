// @vitest-environment jsdom
/**
 * T-5194 (GUI audit F31): the shared conflict resolver speaks the UI language.
 *
 * The read of 23 Dec 2026 found 14 English literals in the file and four more in the props of the
 * confirm dialog: they were written straight into the component, so a ru or a kk administrator read
 * English. Now the phrases come from the catalogue of the shared refusal surfaces
 * (`web/src/components/ui/feedbackMessages.ts`) and the shared words (the button that closes the
 * merge panel, the header of the column of fields) from the glossary (`web/src/i18n/glossary.ts`).
 */
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, render, screen } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import { afterEach, describe, expect, it } from 'vitest'
import { ConflictResolver } from '@/components/ui/ConflictResolver'
import { useUiLocaleStore, type UiLocale } from '@/i18n/uiLocaleStore'
expect.extend(jestDomMatchers)

/** The English texts the file carried before T-5194 (GUI audit F31). */
const OLD_ENGLISH = [
  'This record was updated by another user',
  'Server version is older than local',
  'Choose how to resolve the conflict:',
  'Refetch latest',
  'Merge manually',
  'The server did not include a version stamp',
  'Discard mine',
  'Pick which side wins for each field',
  'Source',
  'Server',
  'Local (draft)',
  'Cancel',
  'Save merged',
  'Discard your local changes?',
  'Your local draft will be removed',
  'Discard',
  'Keep draft',
]

afterEach(() => {
  cleanup()
})

/** Renders the resolver in the language, as the small host of the shared component. */
function renderResolver(locale: UiLocale) {
  useUiLocaleStore.getState().setLocaleTransient(locale)
  return render(
    <ConflictResolver
      serverPayload={{ name: 'Warehouse A', capacity: 120 }}
      localDraft={{ name: 'Warehouse A1', capacity: 150 }}
      conflictVersion="v7"
      onRefetch={() => undefined}
      onSaveMerged={() => undefined}
      onDiscardConfirmed={() => undefined}
    />,
  )
}

/** Nothing of the old English texts is left on the screen. */
function expectNoEnglish() {
  const text = document.body.textContent ?? ''
  for (const literal of OLD_ENGLISH) {
    expect(text, `the resolver still shows the English text '${literal}'`).not.toContain(literal)
  }
}

/** Opens the merge panel and the confirm dialog: the two surfaces that carry the rest of the texts. */
async function openBothSurfaces() {
  await userEvent.setup().click(screen.getByTestId('conflict-merge'))
  await userEvent.setup().click(screen.getByTestId('conflict-discard'))
}

describe('T-5194 the shared conflict resolver speaks the UI language', () => {
  it('ru: no English literal on the screen', async () => {
    renderResolver('ru')
    expectNoEnglish()

    expect(screen.getByRole('heading', { name: 'Эту запись изменил другой пользователь' })).toBeInTheDocument()
    expect(screen.getByTestId('conflict-refetch')).toHaveTextContent('Загрузить актуальную версию')
    expect(screen.getByTestId('conflict-merge')).toHaveTextContent('Объединить вручную')
    expect(screen.getByTestId('conflict-discard')).toHaveTextContent('Отбросить мои изменения')

    await openBothSurfaces()

    // the merge panel: the column headers, the sources and the two buttons
    expect(screen.getByTestId('conflict-merge-panel')).toHaveTextContent('Поле')
    expect(screen.getByTestId('conflict-merge-panel')).toHaveTextContent('Источник')
    expect(screen.getByTestId('conflict-merge-panel')).toHaveTextContent('Сервер')
    expect(screen.getByTestId('conflict-merge-panel')).toHaveTextContent('Локальный (черновик)')
    expect(screen.getByTestId('conflict-merge-panel')).toHaveTextContent('Сохранить объединённое')
    expect(screen.getByTestId('conflict-merge-panel')).toHaveTextContent('Отмена')
    expect(screen.getByTestId('conflict-merge-panel')).toHaveTextContent(
      'Выберите, какая сторона выигрывает по каждому полю.',
    )

    // the confirm dialog of the abandon action
    expect(screen.getByTestId('confirm-dialog')).toHaveTextContent('Отбросить ваши локальные изменения?')
    expect(screen.getByTestId('confirm-dialog')).toHaveTextContent('Ваш локальный черновик будет удалён')
    expect(screen.getByTestId('confirm-dialog-confirm')).toHaveTextContent('Отбросить')
    expect(screen.getByTestId('confirm-dialog-cancel')).toHaveTextContent('Оставить черновик')

    expectNoEnglish()
  })

  it('kk: same', async () => {
    renderResolver('kk')
    expectNoEnglish()

    expect(screen.getByRole('heading', { name: 'Бұл жазбаны басқа пайдаланушы өзгертті' })).toBeInTheDocument()
    expect(screen.getByTestId('conflict-refetch')).toHaveTextContent('Соңғы нұсқаны жүктеу')
    expect(screen.getByTestId('conflict-merge')).toHaveTextContent('Қолмен біріктіру')
    expect(screen.getByTestId('conflict-discard')).toHaveTextContent('Менің өзгерістерімді тастау')

    await openBothSurfaces()

    expect(screen.getByTestId('conflict-merge-panel')).toHaveTextContent('Өріс')
    expect(screen.getByTestId('conflict-merge-panel')).toHaveTextContent('Дерек')
    expect(screen.getByTestId('conflict-merge-panel')).toHaveTextContent('Сервердегі')
    expect(screen.getByTestId('conflict-merge-panel')).toHaveTextContent('Жергідегі (жоба)')
    expect(screen.getByTestId('conflict-merge-panel')).toHaveTextContent('Біріктірілгенді сақтау')
    expect(screen.getByTestId('conflict-merge-panel')).toHaveTextContent('Болдырмау')
    expect(screen.getByTestId('conflict-merge-panel')).toHaveTextContent('Әр жол бойынша қай жақ жеңетін таңдаңыз.')

    expect(screen.getByTestId('confirm-dialog')).toHaveTextContent('Жергідегі өзгерістеріңіз тасталсын ба?')
    expect(screen.getByTestId('confirm-dialog')).toHaveTextContent('Жергідегі жоба жойылып')
    expect(screen.getByTestId('confirm-dialog-confirm')).toHaveTextContent('Тастау')
    expect(screen.getByTestId('confirm-dialog-cancel')).toHaveTextContent('Жобаны қалдыру')

    expectNoEnglish()
  })

  it('en: unchanged text', async () => {
    renderResolver('en')

    expect(screen.getByRole('heading', { name: 'This record was updated by another user' })).toBeInTheDocument()
    expect(screen.getByTestId('conflict-refetch')).toHaveTextContent('Refetch latest')
    expect(screen.getByTestId('conflict-merge')).toHaveTextContent('Merge manually')
    expect(screen.getByTestId('conflict-discard')).toHaveTextContent('Discard mine')

    await openBothSurfaces()

    expect(screen.getByTestId('conflict-merge-panel')).toHaveTextContent('Field')
    expect(screen.getByTestId('conflict-merge-panel')).toHaveTextContent('Source')
    expect(screen.getByTestId('conflict-merge-panel')).toHaveTextContent('Local (draft)')
    expect(screen.getByTestId('conflict-merge-panel')).toHaveTextContent('Save merged')
    expect(screen.getByTestId('conflict-merge-panel')).toHaveTextContent('Pick which side wins for each field.')
    expect(screen.getByTestId('confirm-dialog')).toHaveTextContent('Discard your local changes?')
    expect(screen.getByTestId('confirm-dialog-confirm')).toHaveTextContent('Discard')
    expect(screen.getByTestId('confirm-dialog-cancel')).toHaveTextContent('Keep draft')
  })
})
