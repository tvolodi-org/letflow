// @vitest-environment jsdom
/**
 * T-5193 (GUI audit F31, BP-DESIGNER-07): the entity list browser speaks the UI language.
 *
 * The read of 23 Dec 2026 found seven English literals in the screen (the title, the heading of
 * the filter builder, the sort control, the page-size control and the empty table). They were
 * written straight into the component, so a ru or a kk user read English in every language. Now the
 * screen reads its texts from its own catalogue (`entityListBrowserMessages.ts`).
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

const DEFINITION = {
  id: 'def-tag',
  name: 'tag',
  display_name: 'Tag',
  definition: {
    name: 'tag',
    display_name: 'Tag',
    fields: [{ name: 'name', type: 'string', required: true, queried: true }],
  },
  content_hash: 'x',
  logical_shape_version: 'v1',
  artifact_version_id: 'av1',
  status: 'active',
  inserted_at: '2026-01-01T00:00:00Z',
}

const RECORDS = { items: [], next_cursor: null }

afterEach(() => {
  cleanup()
  vi.clearAllMocks()
})

/** Renders the screen in the language, with the queries answered. */
function renderPage(locale: UiLocale) {
  useUiLocaleStore.getState().setLocaleTransient(locale)
  vi.mocked(useQuery).mockImplementation((opts: unknown) => {
    const { queryKey } = opts as { queryKey: readonly unknown[] }
    if (queryKey[3] === 'definition') {
      return {
        data: DEFINITION,
        isLoading: false,
        isError: false,
        error: null,
        refetch: vi.fn(),
      } as never
    }
    return {
      data: RECORDS,
      isLoading: false,
      isError: false,
      error: null,
      refetch: vi.fn(),
    } as never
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

  it('en: unchanged text', () => {
    const m = entityListBrowserMessages.en
    renderPage('en')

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
})
