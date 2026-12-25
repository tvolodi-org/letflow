// @vitest-environment jsdom
/** T-5194 (GUI audit F31): the fallback surface of the shared query boundary speaks the UI language:
 *  the English literals of the file now come from the catalogue and from the glossary. */
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, render, screen } from '@testing-library/react'
import { afterEach, describe, expect, it } from 'vitest'
import { QueryStateBoundary } from '@/components/ui/QueryStateBoundary'
import { useUiLocaleStore, type UiLocale } from '@/i18n/uiLocaleStore'
expect.extend(jestDomMatchers)

/** The English texts the file carried before T-5194 (GUI audit F31). */
const OLD_ENGLISH = ['This record has been updated by another user. Refresh to see the latest version.', 'Refresh']

afterEach(() => cleanup())

/** Renders the boundary in the language, in the stale-version state without the conflict callbacks. */
function renderBoundary(locale: UiLocale): void {
  useUiLocaleStore.getState().setLocaleTransient(locale)
  render(
    <QueryStateBoundary state="stale-version">
      <p>Loaded content.</p>
    </QueryStateBoundary>,
  )
}

/** Nothing of the old English texts is left on the screen. */
function expectNoEnglish(): void {
  const text = document.body.textContent ?? ''
  for (const literal of OLD_ENGLISH) {
    expect(text, `the boundary still shows the English text '${literal}'`).not.toContain(literal)
  }
}

describe('T-5194 the fallback surface of the query boundary speaks the UI language', () => {
  it('ru: no English literal on the screen', () => {
    renderBoundary('ru')
    expectNoEnglish()
    expect(screen.getByText('Эту запись изменил другой пользователь. Обновите, чтобы увидеть последнюю версию.'))
      .toBeInTheDocument()
    expect(screen.getByRole('button', { name: 'Обновить' })).toBeInTheDocument()
  })

  it('kk: same', () => {
    renderBoundary('kk')
    expectNoEnglish()
    expect(screen.getByText('Бұл жазбаны басқа пайдаланушы өзгертті. Соңғы нұсқаны көру үшін жаңартыңыз.'))
      .toBeInTheDocument()
    expect(screen.getByRole('button', { name: 'Жаңарту' })).toBeInTheDocument()
  })

  it('en: unchanged text', () => {
    renderBoundary('en')
    expect(screen.getByText('This record has been updated by another user. Refresh to see the latest version.'))
      .toBeInTheDocument()
    expect(screen.getByRole('button', { name: 'Refresh' })).toBeInTheDocument()
  })
})
