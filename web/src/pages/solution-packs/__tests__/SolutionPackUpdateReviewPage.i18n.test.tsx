// @vitest-environment jsdom
/**
 * T-5193 (GUI audit F31, BP-DESIGNER-05): the solution-pack update review speaks the UI language.
 *
 * The read of 23 Dec 2026 found two English literals in the screen (the title and the sentence of
 * the empty state). They were written straight into the component, so a ru or a kk administrator
 * read English. Now the screen reads its texts from its own catalogue
 * (`solutionPackUpdateMessages.ts`).
 *
 * The third English literal of the screen — the fallback for the operator who decided, when the
 * session carries no display name — lives on a path the empty state never reaches: it shows only
 * after a decision and an apply that resolved. The cases below render that path (the state of the
 * launcher, the review of a conflicting artefact, a decision on it, an apply that succeeds and a
 * session without a display name), so every entry of the OLD_ENGLISH list below is live.
 */
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { MemoryRouter, Route, Routes } from 'react-router-dom'
import { afterEach, describe, expect, it, vi } from 'vitest'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import { ACCESS_FIXTURES } from '@/auth/access/fixtures'
import { useUiLocaleStore, type UiLocale } from '@/i18n/uiLocaleStore'
import { solutionPackUpdateMessages } from '../solutionPackUpdateMessages'
expect.extend(jestDomMatchers)

/** The session of the mocked `useAuth`. The attribution case needs a session WITHOUT a display
 *  name, so the fallback of the screen (and not a name of the fixture) is what shows. */
const { authSession } = vi.hoisted(() => ({
  authSession: {
    current: {
      token: 'tok',
      display_name: 'Test User',
      tenant_slug: 'fixture-co',
      tenant_id: 'tid-pack',
    } as { token: string; display_name?: string; tenant_slug: string; tenant_id: string },
  },
}))

vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({ session: authSession.current }),
}))

vi.mock('@/api/solutionPacks', async (importOriginal) => {
  const actual = await importOriginal<typeof import('@/api/solutionPacks')>()
  return {
    ...actual,
    solutionPacksApi: {
      ...actual.solutionPacksApi,
      updateReview: vi.fn(),
      updateApply: vi.fn(),
    },
  }
})

import SolutionPackUpdateReviewPage from '../SolutionPackUpdateReviewPage'
import { solutionPacksApi } from '@/api/solutionPacks'

const api = vi.mocked(solutionPacksApi)

/** The English texts the screen carried before T-5193 (GUI audit F31). */
const OLD_ENGLISH = [
  'Review pack update',
  'Start a new review from the pack list.',
  'unknown operator',
]

afterEach(() => {
  cleanup()
  vi.clearAllMocks()
  authSession.current = {
    token: 'tok',
    display_name: 'Test User',
    tenant_slug: 'fixture-co',
    tenant_id: 'tid-pack',
  }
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

/** Renders the screen in the language WITH the state of the launcher (the review of a pack). */
function renderPageWithState(locale: UiLocale) {
  useUiLocaleStore.getState().setLocaleTransient(locale)
  return render(
    <QueryClientProvider client={new QueryClient({ defaultOptions: { queries: { retry: false } } })}>
      <AccessStateProvider state={{ status: 'ready', info: ACCESS_FIXTURES.tenantAdmin }}>
        <MemoryRouter
          initialEntries={[
            {
              pathname: '/solution-packs/pack-a/update-review',
              state: { targetVersion: '2.0.0', theirsArtefacts: [], incomingArtefacts: [] },
            },
          ]}
        >
          <Routes>
            <Route path="/solution-packs/:packId/update-review" element={<SolutionPackUpdateReviewPage />} />
          </Routes>
        </MemoryRouter>
      </AccessStateProvider>
    </QueryClientProvider>,
  )
}

/** The review of one conflicting artefact and an apply that succeeds. Set BEFORE the render: the
 *  review query runs as soon as the screen is mounted. */
function mockTheReview() {
  api.updateReview.mockResolvedValue({
    pack_id: 'pack-a',
    target_version: '2.0.0',
    entries: [
      {
        artefact_type: 'process_definition',
        artefact_id: 'c1',
        classification: 'both_sides_conflict',
        resolved: false,
      },
    ],
    has_unresolved_conflicts: false,
  })
  api.updateApply.mockResolvedValue({
    pack_id: 'pack-a',
    target_version: '2.0.0',
    resolutions_recorded: 1,
    applied_entries: [
      {
        artefact_type: 'process_definition',
        artefact_id: 'c1',
        classification: 'both_sides_conflict',
        action: 'left_unchanged',
      },
    ],
  })
}

/** A decision on the conflicting artefact and an apply that succeeds: the attribution of the
 *  decision (the operator who decided) is on the screen afterwards. */
async function decideAndApply() {
  fireEvent.click(await screen.findByTestId('update-review-resolution-keep-local'))
  await waitFor(() => expect(screen.getByTestId('update-apply-btn')).toBeEnabled())
  fireEvent.click(screen.getByTestId('update-apply-btn'))
  return screen.findByTestId('update-attribution-entry')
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

describe('T-5193 the operator of a decision is named in the UI language', () => {
  it('ru: the operator of a session without a display name is the Russian word', async () => {
    authSession.current = { token: 'tok', tenant_slug: 'fixture-co', tenant_id: 'tid-pack' }
    mockTheReview()
    renderPageWithState('ru')

    const attribution = await decideAndApply()

    expect(attribution).toHaveTextContent('неизвестный оператор')
    expectNoEnglish()
  })

  it('kk: same', async () => {
    authSession.current = { token: 'tok', tenant_slug: 'fixture-co', tenant_id: 'tid-pack' }
    mockTheReview()
    renderPageWithState('kk')

    const attribution = await decideAndApply()

    expect(attribution).toHaveTextContent('белгісіз оператор')
    expectNoEnglish()
  })

  it('en: the English word is unchanged', async () => {
    authSession.current = { token: 'tok', tenant_slug: 'fixture-co', tenant_id: 'tid-pack' }
    mockTheReview()
    renderPageWithState('en')

    const attribution = await decideAndApply()

    expect(attribution).toHaveTextContent('unknown operator')
  })
})
