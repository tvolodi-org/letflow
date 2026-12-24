// @vitest-environment jsdom
/**
 * T-5193 (GUI audit F31, BP-DESIGNER-05): the solution-pack update review speaks the UI language.
 *
 * The read of 23 Dec 2026 found two English literals in the screen (the title and the sentence of
 * the empty state). They were written straight into the component, so a ru or a kk administrator
 * read English. Now the screen reads its texts from its own catalogue
 * (`solutionPackUpdateMessages.ts`).
 */
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, render, screen } from '@testing-library/react'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { MemoryRouter, Route, Routes } from 'react-router-dom'
import { afterEach, describe, expect, it, vi } from 'vitest'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import { ACCESS_FIXTURES } from '@/auth/access/fixtures'
import { useUiLocaleStore, type UiLocale } from '@/i18n/uiLocaleStore'
import { solutionPackUpdateMessages } from '../solutionPackUpdateMessages'
expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({
    session: { token: 'tok', display_name: 'Test User', tenant_slug: 'fixture-co', tenant_id: 'tid-pack' },
  }),
}))

import SolutionPackUpdateReviewPage from '../SolutionPackUpdateReviewPage'

/** The English texts the screen carried before T-5193 (GUI audit F31). */
const OLD_ENGLISH = [
  'Review pack update',
  'Start a new review from the pack list.',
  'unknown operator',
]

afterEach(() => {
  cleanup()
  vi.clearAllMocks()
})

/** Renders the screen in the language, without the state of the launcher (the empty state). */
function renderPage(locale: UiLocale) {
  useUiLocaleStore.getState().setLocaleTransient(locale)
  return render(
    <QueryClientProvider client={new QueryClient({ defaultOptions: { queries: { retry: false } } })}>
      <AccessStateProvider state={{ status: 'ready', info: ACCESS_FIXTURES.tenantAdmin }}>
        <MemoryRouter initialEntries={['/solution-packs/pack-a/update-review']}>
          <Routes>
            <Route path="/solution-packs/:packId/update-review" element={<SolutionPackUpdateReviewPage />} />
          </Routes>
        </MemoryRouter>
      </AccessStateProvider>
    </QueryClientProvider>,
  )
}

/** Nothing of the old English texts is left on the screen. */
function expectNoEnglish() {
  const text = document.body.textContent ?? ''
  for (const literal of OLD_ENGLISH) {
    expect(text, `the screen still shows the English text '${literal}'`).not.toContain(literal)
  }
}

describe('T-5193 the solution-pack update review speaks the UI language', () => {
  it('ru: no English literal on the screen', () => {
    const m = solutionPackUpdateMessages.ru
    renderPage('ru')

    expectNoEnglish()

    expect(screen.getByTestId('page-layout-title')).toHaveTextContent(m.reviewTitle)
    expect(screen.getByTestId('solution-pack-review-empty-state')).toHaveTextContent(m.reviewEmpty)
  })

  it('kk: same', () => {
    const m = solutionPackUpdateMessages.kk
    renderPage('kk')

    expectNoEnglish()

    expect(screen.getByTestId('page-layout-title')).toHaveTextContent(m.reviewTitle)
    expect(screen.getByTestId('solution-pack-review-empty-state')).toHaveTextContent(m.reviewEmpty)
  })

  it('en: unchanged text', () => {
    // The English words are asserted literally (not through the catalogue object the screen
    // renders): a change of the English text has to fail this test.
    renderPage('en')

    expect(screen.getByTestId('page-layout-title')).toHaveTextContent('Review pack update')
    expect(screen.getByTestId('solution-pack-review-empty-state')).toHaveTextContent(
      'Start a new review from the pack list.',
    )
  })
})
