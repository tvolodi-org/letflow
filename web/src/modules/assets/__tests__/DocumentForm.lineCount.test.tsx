// @vitest-environment jsdom
/** T-5435: the badge of the card of the lines and the count of the toolbar of the lines editor show ONE
 *  number, also in the assets (the design: "the badge and '0 of 1000' show the same number: all lines,
 *  saved and new"). A document that was not touched has no line yet: the badge says 0 and the count
 *  says "0 of 100 lines".
 *  Covers src/components/ui/lines/LFLinesEditor.tsx (the editor owns the rule of the empty document and
 *  reports its number) and the three editors of the assets documents — AssetLinesEditor.tsx (the kind
 *  "commission"), OpeningLinesEditor.tsx (the kind "opening") and KindChangeLinesEditor.tsx (the kind
 *  "kind_change"): the badge of the card of each of them and, in the layout of tabs, the badge of the
 *  tab of the lines. */
import { afterEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, screen, waitFor } from '@testing-library/react'
import { LIST, MASTERS, fakeMasters, renderAssets, withPost } from './registerTestKit'
import { useUiLocaleStore } from '@/i18n/uiLocaleStore'

expect.extend(jestDomMatchers)
vi.mock('@/auth/AuthContext', () => ({ useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid-assets' }, isAuthenticated: true }) }))
const clientMock = vi.hoisted(() => ({ post: vi.fn(), patch: vi.fn(), get: vi.fn(), put: vi.fn(), delete: vi.fn() }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))
afterEach(() => { cleanup(); vi.resetAllMocks(); localStorage.clear(); useUiLocaleStore.setState({ choice: null }) })

/** The number next to the title of the card of the lines (the badge). */
const badge = () => screen.getByTestId('lines-card').querySelector('.lf-count')?.textContent ?? ''
/** The count of the toolbar of the editor ("0 of 100 lines"). */
const count = () => document.querySelector('.lf-le__count')?.textContent ?? ''
/** The number of the count of the toolbar (the limit of the kind of the document follows it). */
const countBeforeLimit = () => count().split(' of ')[0] ?? ''
/** The number on the tab of the lines (the badge of the tab). */
const tabBadge = () => screen.getByTestId('document-tab-lines').querySelector('.lf-count')?.textContent ?? ''

/** Opens a new document of the kind `kind`. The layout of the form is the choice of the user
 *  (the preferences read); the layout of tabs shows the badge of the tab of the lines. */
async function openNewDocument(kind: string, layout: 'row' | 'tabs' = 'row') {
  fakeMasters(clientMock, MASTERS)
  clientMock.get.mockImplementation(async (path: string) => {
    if (path === '/api/v1/me/preferences') {
      return { effective: { 'ui.document_layout': layout }, tenant_defaults: {} }
    }
    return { rows: [], next_cursor: null }
  })
  renderAssets(`${LIST}/new?kind=${kind}`, withPost)
  await screen.findByTestId('document-form')
  if (layout === 'row') await screen.findByTestId('lines-card')
}

describe('the badge of the lines and the count of the toolbar are one number (the assets)', () => {
  it('a document of the kind "commission" that was not touched has no line: the badge and the count say 0', async () => {
    await openNewDocument('commission')
    await waitFor(() => expect(count()).not.toBe(''))
    expect(badge()).toBe('0')
    expect(count()).toBe('0 of 100 lines')
  })

  it('the same for the document of the kind "opening"', async () => {
    await openNewDocument('opening')
    await waitFor(() => expect(count()).not.toBe(''))
    expect(badge()).toBe('0')
    expect(countBeforeLimit()).toBe('0')
  })

  it('the same for the document of the kind "kind_change"', async () => {
    await openNewDocument('kind_change')
    await waitFor(() => expect(count()).not.toBe(''))
    expect(badge()).toBe('0')
    expect(countBeforeLimit()).toBe('0')
  })

  it('the badge of the tab of the lines says the same number as the badge of the card', async () => {
    await openNewDocument('commission', 'tabs')
    await waitFor(() => expect(tabBadge()).not.toBe(''))
    expect(tabBadge()).toBe('0')
  })
})
