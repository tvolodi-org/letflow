// @vitest-environment jsdom
/**
 * T-5193 (GUI audit F31, BP-DESIGNER-05): the solution-pack update launcher speaks the UI language.
 *
 * The read of 23 Dec 2026 found four English literals in the screen (the title, the label of the
 * pack id field, the label of the document editor and the text of the button). They were written
 * straight into the component, so a ru or a kk administrator read English. Now the screen reads its
 * texts from its own catalogue (`solutionPackUpdateMessages.ts`).
 */
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, screen } from '@testing-library/react'
import { MemoryRouter } from 'react-router-dom'
import { afterEach, describe, expect, it, vi } from 'vitest'
import { renderWithAccess } from '@/auth/access/testing'
import { useUiLocaleStore, type UiLocale } from '@/i18n/uiLocaleStore'
import { solutionPackUpdateMessages } from '../solutionPackUpdateMessages'
expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({
    session: { token: 'tok', display_name: 'Test User', tenant_slug: 'fixture-co', tenant_id: 'tid-pack' },
  }),
}))

import SolutionPackUpdateLauncherPage from '../SolutionPackUpdateLauncherPage'

/** The English texts the screen carried before T-5193 (GUI audit F31). */
const OLD_ENGLISH = [
  'Solution pack update',
  'Pack id',
  'Offered pack document',
  'Review update',
  'Pack document is missing "version".',
  'Failed to prepare the update review.',
]

afterEach(() => {
  cleanup()
  vi.clearAllMocks()
})

/** Renders the screen in the language. */
function renderPage(locale: UiLocale) {
  useUiLocaleStore.getState().setLocaleTransient(locale)
  return renderWithAccess(
    <MemoryRouter>
      <SolutionPackUpdateLauncherPage />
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
}

/** Fills the form with a pack id and a document the server would refuse, and presses the button. */
function submitRefusedDocument(): void {
  fireEvent.change(screen.getByTestId('solution-pack-id-input'), { target: { value: 'pack-a' } })
  fireEvent.change(screen.getByTestId('json-editor-textarea'), {
    target: { value: '{"definitions": []}' },
  })
  fireEvent.click(screen.getByTestId('solution-pack-review-btn'))
}

describe('T-5193 the solution-pack update launcher speaks the UI language', () => {
  it('ru: no English literal on the screen', async () => {
    const m = solutionPackUpdateMessages.ru
    renderPage('ru')

    expectNoEnglish()

    expect(screen.getByTestId('page-layout-title')).toHaveTextContent(m.launcherTitle)
    expect(screen.getByText(m.launcherPackId)).toBeInTheDocument()
    expect(screen.getByTestId('json-editor-label')).toHaveTextContent(m.launcherDocument)
    expect(screen.getByRole('button', { name: m.launcherReview })).toBeInTheDocument()

    // the refusal of the client-side pre-check is in the language too
    submitRefusedDocument()
    expect(await screen.findByTestId('solution-pack-launcher-error')).toHaveTextContent(
      m.launcherErrorMissingVersion,
    )
    expectNoEnglish()
  })

  it('kk: same', async () => {
    const m = solutionPackUpdateMessages.kk
    renderPage('kk')

    expectNoEnglish()

    expect(screen.getByTestId('page-layout-title')).toHaveTextContent(m.launcherTitle)
    expect(screen.getByText(m.launcherPackId)).toBeInTheDocument()
    expect(screen.getByTestId('json-editor-label')).toHaveTextContent(m.launcherDocument)
    expect(screen.getByRole('button', { name: m.launcherReview })).toBeInTheDocument()

    submitRefusedDocument()
    expect(await screen.findByTestId('solution-pack-launcher-error')).toHaveTextContent(
      m.launcherErrorMissingVersion,
    )
    expectNoEnglish()
  })

  it('en: unchanged text', async () => {
    const m = solutionPackUpdateMessages.en
    renderPage('en')

    expect(screen.getByTestId('page-layout-title')).toHaveTextContent(m.launcherTitle)
    expect(screen.getByText(m.launcherPackId)).toBeInTheDocument()
    expect(screen.getByTestId('json-editor-label')).toHaveTextContent(m.launcherDocument)
    expect(screen.getByRole('button', { name: m.launcherReview })).toBeInTheDocument()

    submitRefusedDocument()
    expect(await screen.findByTestId('solution-pack-launcher-error')).toHaveTextContent(
      m.launcherErrorMissingVersion,
    )
  })
})
