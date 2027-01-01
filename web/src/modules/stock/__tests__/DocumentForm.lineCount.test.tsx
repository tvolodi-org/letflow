// @vitest-environment jsdom
/** T-5435: the badge of the card of the lines and the count of the toolbar of the lines editor show ONE
 *  number. The number is the number of the saved lines: T-5604 (the GUI audit of 29 Dec 2026, "Saved lines
 *  of a document: readable columns") settled that a line nobody has filled is not a saved line, so the
 *  counter of the editor, the badge of the card and the badge of the tab count the saved lines and say
 *  the same thing.
 *  A document that was not touched has no line yet: the badge says 0 and the count says "0 of 1000 lines".
 *  A line the user adds and does not fill is not a saved line either: the badge and the count stay 0.
 *  A line the user fills is a saved line: the badge says 1 and the count says "1 of 1000 lines".
 *  Covers src/components/ui/lines/LFLinesEditor.tsx (the editor owns the number and reports it),
 *  src/components/ui/lines/savedLines.ts (the rule of a blank line), src/modules/stock/documents/LinesEditor.tsx
 *  (the badge of the card) and src/modules/stock/documents/DocumentForm.tsx (the badge of the tab). */
import { afterEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, screen, waitFor } from '@testing-library/react'
import { LIST, MASTERS, addFirstLine, fakeMasters, pickItem, renderStock, withPost } from './stockTestKit'
import { useUiLocaleStore } from '@/i18n/uiLocaleStore'

expect.extend(jestDomMatchers)
vi.mock('@/auth/AuthContext', () => ({ useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid-stock' }, isAuthenticated: true }) }))
const clientMock = vi.hoisted(() => ({ post: vi.fn(), patch: vi.fn(), get: vi.fn(), put: vi.fn(), delete: vi.fn(), postWithHeaders: vi.fn() }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))
afterEach(() => { cleanup(); vi.resetAllMocks(); localStorage.clear(); useUiLocaleStore.setState({ choice: null }) })

/** The number next to the title of the card of the lines (the badge). */
const badge = () => screen.getByTestId('lines-card').querySelector('.lf-count')?.textContent ?? ''
/** The count of the toolbar of the editor ("0 of 1000 lines"). */
const count = () => document.querySelector('.lf-le__count')?.textContent ?? ''
/** The number on the tab of the lines (the badge of the tab). */
const tabBadge = () => screen.getByTestId('document-tab-lines').querySelector('.lf-count')?.textContent ?? ''

/** Opens a new document. The layout of the form is the choice of the user (the preferences read);
 *  the layout of tabs shows the badge of the tab of the lines. */
async function openNewDocument(layout: 'row' | 'tabs' = 'row') {
  fakeMasters(clientMock, MASTERS)
  clientMock.get.mockImplementation(async (path: string) => {
    if (path === '/api/v1/me/preferences') {
      return { effective: { 'ui.document_layout': layout }, tenant_defaults: {} }
    }
    return { rows: [], next_cursor: null }
  })
  renderStock(`${LIST}/new?kind=receipt`, withPost)
  await screen.findByTestId('document-form')
  if (layout === 'row') await screen.findByTestId('lines-card')
}

describe('the badge of the lines and the count of the toolbar are one number', () => {
  it('a document that was not touched has no line: the badge and the count say 0', async () => {
    await openNewDocument()
    await waitFor(() => expect(count()).not.toBe(''))
    expect(badge()).toBe('0')
    expect(count()).toBe('0 of 1000 lines')
  })

  it('a line the user adds and does not fill is not a saved line: the badge and the count stay 0', async () => {
    await openNewDocument()
    await waitFor(() => expect(count()).not.toBe(''))
    await addFirstLine()
    await waitFor(() => expect(count()).toBe('0 of 1000 lines'))
    expect(badge()).toBe('0')
  })

  it('a line the user fills is a saved line: the badge and the count say 1', async () => {
    await openNewDocument()
    await waitFor(() => expect(count()).not.toBe(''))
    const row = await addFirstLine()
    await pickItem(row, 'i1')
    await waitFor(() => expect(count()).toBe('1 of 1000 lines'))
    expect(badge()).toBe('1')
  })

  it('the badge of the tab of the lines says the same number as the badge of the card', async () => {
    await openNewDocument('tabs')
    await waitFor(() => expect(tabBadge()).not.toBe(''))
    expect(tabBadge()).toBe('0')
  })
})
