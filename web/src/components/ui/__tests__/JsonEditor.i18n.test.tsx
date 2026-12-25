// @vitest-environment jsdom
/** T-5194 (GUI audit F31): the shared JSON editor speaks the UI language: the English literal of the
 *  file (the read of 23 Dec 2026) now comes from the catalogue of the shared components. */
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, render, screen } from '@testing-library/react'
import { afterEach, describe, expect, it } from 'vitest'
import { JsonEditor } from '@/components/ui/JsonEditor'
import { useUiLocaleStore, type UiLocale } from '@/i18n/uiLocaleStore'
expect.extend(jestDomMatchers)

/** The English texts the file carried before T-5194 (GUI audit F31). */
const OLD_ENGLISH = ['Invalid JSON']

afterEach(() => cleanup())

/** Renders the editor with a malformed value in the language, as the small host of the component. */
function renderEditor(locale: UiLocale): void {
  useUiLocaleStore.getState().setLocaleTransient(locale)
  render(<JsonEditor value="{ invalid" onChange={() => undefined} label="Payload" />)
}

/** Nothing of the old English texts is left on the screen. */
function expectNoEnglish(): void {
  const text = document.body.textContent ?? ''
  for (const literal of OLD_ENGLISH) {
    expect(text, `the editor still shows the English text '${literal}'`).not.toContain(literal)
  }
}

describe('T-5194 the shared JSON editor speaks the UI language', () => {
  it('ru: no English literal on the screen', () => {
    renderEditor('ru')
    expectNoEnglish()
    expect(screen.getByTestId('json-editor-error')).toHaveTextContent('Недопустимый JSON')
  })

  it('kk: same', () => {
    renderEditor('kk')
    expectNoEnglish()
    expect(screen.getByTestId('json-editor-error')).toHaveTextContent('Жарамсыз JSON')
  })

  it('en: unchanged text', () => {
    renderEditor('en')
    expect(screen.getByTestId('json-editor-error')).toHaveTextContent('Invalid JSON')
  })
})
