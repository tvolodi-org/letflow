// @vitest-environment jsdom
/**
 * T-5193 (GUI audit F31, BP-DESIGNER-07): the entity list browser speaks the UI language.
 *
 * The read of 23 Dec 2026 found seven English literals in the screen (the title, the heading of
 * the filter builder, the sort control, the page-size control and the empty table). They were
 * written straight into the component, so a ru or a kk user read English in every language. Now the
 * screen reads its texts from its own catalogue (`entityListBrowserMessages.ts`) and the words of
 * the platform from the glossary (`web/src/i18n/glossary.ts`).
 */
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, render, screen } from '@testing-library/react'
import { MemoryRouter, Route, Routes } from 'react-router-dom'
import { afterEach, describe, expect, it, vi } from 'vitest'
import { useUiLocaleStore, type UiLocale } from '@/i18n/uiLocaleStore'
import { entityListBrowserMessages, fillEntityListBrowser } from '../entityListBrowserMessages'
expect.extend(jestDomMatchers)

vi.mock('@tanstack/react-query', () => ({ useQuery: vi.fn() }))

vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({
    session: {
      token: 'tok',
      display_name: 'Test User',
      tenant_slug: 'fixture-co',
      tenant_id: 'tid-entity-list-browser',
      tenant_type: 'test',
    },
    isAuthenticated: true,
  }),
}))

vi.mock('@/api/entities', () => ({
  entitiesApi: { getActiveDefinition: vi.fn(), queryRecords: vi.fn() },
}))

import { useQuery } from '@tanstack/react-query'
import { EntityListBrowserPage } from '../EntityListBrowserPage'

/** The English texts the screen carried before T-5193 (GUI audit F31). */
const OLD_ENGLISH = [
  'Browse:',
  'Filters',
  'Sort by',
  'Ascending',
  'Descending',
  '(none)',
  'Page size',
  'No records found.',
  'Search',
  'Searching…',
]

/**
 * The words of a boolean cell. They are asserted by their exact text and not by the substring
 * list above: "No" is a substring of many words, so a substring check would answer a question
 * nobody asked.
 */
const BOOLEAN_ENGLISH = ['Yes', 'No']

const DEFINITION = {
  id: 'def-tag',
  name: 'tag',
  display_name: 'Tag',
  definition: {
    name: 'tag',
    display_name: 'Tag',
    fields: [
      { name: 'name', type: 'string', required: true, queried: true },
      { name: 'active', type: 'boolean', required: false, queried: true },
    ],
  },
  content_hash: 'x',
  logical_shape_version: 'v1',
  artifact_version_id: 'av1',
  status: 'active',
  inserted_at: '2026-01-01T00:00:00Z',
}

const RECORDS = { items: [], next_cursor: null }

/** Two records, one of them with a boolean field set, one without. */
const RECORDS_WITH_ROWS = {
  items: [
    { record_id: 'rec-1', field_values: { name: 'Alpha', active: true } },
    { record_id: 'rec-2', field_values: { name: 'Beta', active: false } },
  ],
  next_cursor: null,
}

/** What the records query answers. */
type RecordsAnswer =
  | { kind: 'empty' }
  | { kind: 'rows' }
  | { kind: 'loading' }
  | { kind: 'error'; error: unknown }

afterEach(() => {
  cleanup()
  vi.clearAllMocks()
})

/** Renders the screen in the language, with the queries answered. */
function renderPage(locale: UiLocale, records: RecordsAnswer = { kind: 'empty' }) {
  useUiLocaleStore.getState().setLocaleTransient(locale)
  vi.mocked(useQuery).mockImplementation((opts: unknown) => {
    const { queryKey } = opts as { queryKey: readonly unknown[] }
    // the keys of the entities queries: ['tenant', <tenant>, 'entities', <what>, ...]
    if (queryKey[3] === 'definition') {
      return {
        data: DEFINITION,
        isLoading: false,
        isError: false,
        error: null,
        refetch: vi.fn(),
      } as never
    }
    if (queryKey[3] === 'browser') {
      if (records.kind === 'loading') {
        return { data: undefined, isLoading: true, isError: false, error: null, refetch: vi.fn() } as never
      }
      if (records.kind === 'error') {
        return {
          data: undefined,
          isLoading: false,
          isError: true,
          error: records.error,
          refetch: vi.fn(),
        } as never
      }
      return {
        data: records.kind === 'rows' ? RECORDS_WITH_ROWS : RECORDS,
        isLoading: false,
        isError: false,
        error: null,
        refetch: vi.fn(),
      } as never
    }
    // the saved views of the type
    return { data: { items: [] }, isLoading: false, isError: false, error: null, refetch: vi.fn() } as never
  })
  return render(
    <MemoryRouter initialEntries={['/entities/tag']}>
      <Routes>
        <Route path="/entities/:entityType" element={<EntityListBrowserPage />} />
      </Routes>
    </MemoryRouter>,
  )
}

/** Nothing of the old English texts is left on the screen. */
function expectNoEnglish() {
  const text = document.body.textContent ?? ''
  for (const literal of OLD_ENGLISH) {
    expect(text, `the screen still shows the English text '${literal}'`).not.toContain(literal)
  }
}

/** A boolean cell shows the word of the language, never the English one. */
function expectBooleanInLanguage(yes: string, no: string) {
  for (const literal of BOOLEAN_ENGLISH) {
    expect(screen.queryByText(literal), `the screen still shows the English text '${literal}'`).toBeNull()
  }
  expect(screen.getByText(yes)).toBeInTheDocument()
  expect(screen.getByText(no)).toBeInTheDocument()
}

describe('T-5193 the entity list browser speaks the UI language', () => {
  it('ru: no English literal on the screen', () => {
    const m = entityListBrowserMessages.ru
    renderPage('ru')

    expectNoEnglish()

    expect(screen.getByTestId('page-layout-title')).toHaveTextContent(
      fillEntityListBrowser(m.title, { entityType: 'tag' }),
    )
    expect(screen.getByText(m.filters)).toBeInTheDocument()
    expect(screen.getByLabelText(m.sortBy)).toBeInTheDocument()
    expect(screen.getByRole('option', { name: m.sortAsc })).toBeInTheDocument()
    expect(screen.getByRole('option', { name: m.sortDesc })).toBeInTheDocument()
    expect(screen.getByLabelText(m.pageSize)).toBeInTheDocument()
    expect(screen.getByText(m.empty)).toBeInTheDocument()
    expect(screen.getByRole('button', { name: m.search })).toBeInTheDocument()
  })

  it('kk: same', () => {
    const m = entityListBrowserMessages.kk
    renderPage('kk')

    expectNoEnglish()

    expect(screen.getByTestId('page-layout-title')).toHaveTextContent(
      fillEntityListBrowser(m.title, { entityType: 'tag' }),
    )
    expect(screen.getByText(m.filters)).toBeInTheDocument()
    expect(screen.getByLabelText(m.sortBy)).toBeInTheDocument()
    expect(screen.getByRole('option', { name: m.sortAsc })).toBeInTheDocument()
    expect(screen.getByRole('option', { name: m.sortDesc })).toBeInTheDocument()
    expect(screen.getByLabelText(m.pageSize)).toBeInTheDocument()
    expect(screen.getByText(m.empty)).toBeInTheDocument()
    expect(screen.getByRole('button', { name: m.search })).toBeInTheDocument()
  })

  it('ru: a boolean cell shows the Russian words', () => {
    renderPage('ru', { kind: 'rows' })

    expectNoEnglish()

    expectBooleanInLanguage('Да', 'Нет')
  })

  it('kk: a boolean cell shows the Kazakh words', () => {
    renderPage('kk', { kind: 'rows' })

    expectNoEnglish()

    expectBooleanInLanguage('Иә', 'Жоқ')
  })

  it('ru: a page size the server refuses is in the language', () => {
    const m = entityListBrowserMessages.ru
    renderPage('ru', { kind: 'error', error: { status: 400 } })

    expectNoEnglish()

    expect(screen.getByTestId('page-size-error')).toHaveTextContent(m.pageSizeTooLarge)
  })

  it('kk: a page size the server refuses is in the language', () => {
    const m = entityListBrowserMessages.kk
    renderPage('kk', { kind: 'error', error: { status: 400 } })

    expectNoEnglish()

    expect(screen.getByTestId('page-size-error')).toHaveTextContent(m.pageSizeTooLarge)
  })

  it('ru: an error without a readable detail is in the language', () => {
    const m = entityListBrowserMessages.ru
    renderPage('ru', { kind: 'error', error: { status: 500 } })

    expectNoEnglish()

    expect(screen.getByTestId('query-error-banner')).toHaveTextContent(m.errorGeneric)
  })

  it('kk: an error without a readable detail is in the language', () => {
    const m = entityListBrowserMessages.kk
    renderPage('kk', { kind: 'error', error: { status: 500 } })

    expectNoEnglish()

    expect(screen.getByTestId('query-error-banner')).toHaveTextContent(m.errorGeneric)
  })

  it('ru: the button of a running search says so in the language', () => {
    const m = entityListBrowserMessages.ru
    renderPage('ru', { kind: 'loading' })

    expectNoEnglish()

    expect(screen.getByTestId('search-button')).toHaveTextContent(m.searching)
  })

  it('kk: the button of a running search says so in the language', () => {
    const m = entityListBrowserMessages.kk
    renderPage('kk', { kind: 'loading' })

    expectNoEnglish()

    expect(screen.getByTestId('search-button')).toHaveTextContent(m.searching)
  })

  it('en: unchanged text', () => {
    // The English words are asserted literally (not through the catalogue object the screen
    // renders): a change of the English text has to fail this test.
    renderPage('en')

    expect(screen.getByTestId('page-layout-title')).toHaveTextContent('Browse: tag')
    expect(screen.getByText('Filters')).toBeInTheDocument()
    expect(screen.getByLabelText('Sort by')).toBeInTheDocument()
    expect(screen.getByRole('option', { name: 'Ascending' })).toBeInTheDocument()
    expect(screen.getByRole('option', { name: 'Descending' })).toBeInTheDocument()
    expect(screen.getByLabelText('Page size')).toBeInTheDocument()
    expect(screen.getByText('No records found.')).toBeInTheDocument()
    expect(screen.getByRole('button', { name: 'Search' })).toBeInTheDocument()
  })

  it('en: a boolean cell shows the English words', () => {
    renderPage('en', { kind: 'rows' })

    expect(screen.getByText('Yes')).toBeInTheDocument()
    expect(screen.getByText('No')).toBeInTheDocument()
  })
})
