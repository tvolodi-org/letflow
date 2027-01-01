// @vitest-environment jsdom
/** T-5435: the badge of the card of the lines and the count of the toolbar of the lines editor show ONE
 *  number, also in the assets (the design: "the badge and '0 of 1000' show the same number: all lines,
 *  saved and new"). A document that was not touched has no line yet: the badge says 0 and the count
 *  says "0 of 1000 lines".
 *  Covers src/components/ui/lines/LFLinesEditor.tsx (the editor owns the rule of the empty document and
 *  reports its number), src/modules/assets/documents/AssetLinesEditor.tsx (the badge of the card),
 *  src/modules/assets/documents/OpeningLinesEditor.tsx and
 *  src/modules/assets/documents/KindChangeLinesEditor.tsx (the same badge of the other two editors). */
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
/** The count of the toolbar of the editor ("0 of 1000 lines"). */
const count = () => document.querySelector('.lf-le__count')?.textContent ?? ''

async function openNewDocument() {
  fakeMasters(clientMock, MASTERS)
  clientMock.get.mockResolvedValue({ rows: [], next_cursor: null })
  renderAssets(`${LIST}/new?kind=commission`, withPost)
  await screen.findByTestId('document-form')
  await screen.findByTestId('lines-card')
}

describe('the badge of the lines and the count of the toolbar are one number (the assets)', () => {
  it('a document that was not touched has no line: the badge and the count say 0', async () => {
    await openNewDocument()
    await waitFor(() => expect(count()).not.toBe(''))
    expect(badge()).toBe('0')
    expect(count()).toBe('0 of 100 lines')
  })
})
