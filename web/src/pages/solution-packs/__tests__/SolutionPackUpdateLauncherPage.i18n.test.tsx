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

/**
 * The document editor is replaced by a stub that hands every value over as accepted.
 *
 * The real editor (`@/components/ui/JsonEditor`) refuses malformed JSON before the button of the
 * launcher becomes clickable, so the screen's own "not valid JSON" refusal is reachable only
 * through an editor that reports the value as accepted. The stub is that editor: it renders the
 * same label and the same textarea, and reports the value as accepted, so every refusal of the
 * launcher can be rendered one by one.
 */
vi.mock('@/components/ui/JsonEditor', async () => {
  const { createElement } = await import('react')
  return {
    JsonEditor: ({
      label,
      value,
      onChange,
    }: {
      label: string
      value: string
      onChange: (value: string, isValid: boolean) => void
    }) =>
      createElement(
        'div',
        null,
        createElement('label', { 'data-testid': 'json-editor-label' }, label),
        createElement('textarea', {
          'data-testid': 'json-editor-textarea',
          value,
          onChange: (e: { target: { value: string } }) => onChange(e.target.value, true),
        }),
      ),
  }
})

vi.mock('@/api/solutionPacks', () => ({
  solutionPacksApi: {
    fetchTenantArtefactGraph: vi.fn(),
    listOverrides: vi.fn(),
  },
}))

import { solutionPacksApi } from '@/api/solutionPacks'
import SolutionPackUpdateLauncherPage from '../SolutionPackUpdateLauncherPage'

/** The English texts the screen carried before T-5193 (GUI audit F31). */
const OLD_ENGLISH = [
  'Solution pack update',
  'Pack id',
  'Offered pack document',
  'Review update',
  'Not valid JSON.',
  'Pack document must be a JSON object.',
  'Pack document is missing "version".',
  'Pack document is missing "definitions[]".',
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

/** Fills the form with a pack id and the given document, and presses the button. */
function submitDocument(documentText: string): void {
  fireEvent.change(screen.getByTestId('solution-pack-id-input'), { target: { value: 'pack-a' } })
  fireEvent.change(screen.getByTestId('json-editor-textarea'), {
    target: { value: documentText },
  })
  fireEvent.click(screen.getByTestId('solution-pack-review-btn'))
}

/** Fills the form with a pack id and a document the server would refuse, and presses the button. */
function submitRefusedDocument(): void {
  submitDocument('{"definitions": []}')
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

  it('ru: every refusal of the screen is in the language', async () => {
    const m = solutionPackUpdateMessages.ru
    renderPage('ru')

    // a document that is not JSON at all
    submitDocument('{ not json')
    expect(await screen.findByTestId('solution-pack-launcher-error')).toHaveTextContent(
      m.launcherErrorNotJson,
    )

    // a JSON value that is not an object
    submitDocument('null')
    expect(await screen.findByTestId('solution-pack-launcher-error')).toHaveTextContent(
      m.launcherErrorNotObject,
    )

    // an object without the definitions
    submitDocument('{"version": "1"}')
    expect(await screen.findByTestId('solution-pack-launcher-error')).toHaveTextContent(
      m.launcherErrorMissingDefinitions,
    )

    // a document the server refuses to prepare a review for
    vi.mocked(solutionPacksApi.fetchTenantArtefactGraph).mockRejectedValueOnce('the server said no')
    submitDocument('{"version": "1", "definitions": [{"definition_id": "adapted-proc"}]}')
    expect(await screen.findByTestId('solution-pack-launcher-error')).toHaveTextContent(
      m.launcherErrorFailed,
    )

    expectNoEnglish()
  })

  it('kk: every refusal of the screen is in the language', async () => {
    const m = solutionPackUpdateMessages.kk
    renderPage('kk')

    submitDocument('{ not json')
    expect(await screen.findByTestId('solution-pack-launcher-error')).toHaveTextContent(
      m.launcherErrorNotJson,
    )

    submitDocument('null')
    expect(await screen.findByTestId('solution-pack-launcher-error')).toHaveTextContent(
      m.launcherErrorNotObject,
    )

    submitDocument('{"version": "1"}')
    expect(await screen.findByTestId('solution-pack-launcher-error')).toHaveTextContent(
      m.launcherErrorMissingDefinitions,
    )

    vi.mocked(solutionPacksApi.fetchTenantArtefactGraph).mockRejectedValueOnce('the server said no')
    submitDocument('{"version": "1", "definitions": [{"definition_id": "adapted-proc"}]}')
    expect(await screen.findByTestId('solution-pack-launcher-error')).toHaveTextContent(
      m.launcherErrorFailed,
    )

    expectNoEnglish()
  })

  it('en: unchanged text', async () => {
    // The English words are asserted literally (not through the catalogue object the screen
    // renders): a change of the English text has to fail this test.
    renderPage('en')

    expect(screen.getByTestId('page-layout-title')).toHaveTextContent('Solution pack update')
    expect(screen.getByText('Pack id')).toBeInTheDocument()
    expect(screen.getByTestId('json-editor-label')).toHaveTextContent('Offered pack document')
    expect(screen.getByRole('button', { name: 'Review update' })).toBeInTheDocument()

    submitRefusedDocument()
    expect(await screen.findByTestId('solution-pack-launcher-error')).toHaveTextContent(
      'Pack document is missing "version".',
    )
  })
})
