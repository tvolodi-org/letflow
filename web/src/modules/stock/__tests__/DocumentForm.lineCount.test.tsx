// @vitest-environment jsdom
/** T-5435: the badge of the card of the lines and the count of the toolbar of the lines editor show ONE
 *  number (the design: "the badge and '0 of 1000' show the same number: all lines, saved and new").
 *  A document that was not touched has no line yet: the badge says 0 and the count says "0 of 1000 lines".
 *  A line the user adds is a line: the badge says 1 and the count says "1 of 1000 lines".
 *  Covers src/components/ui/lines/LFLinesEditor.tsx (the editor owns the rule of the empty document and
 *  reports its number), src/modules/stock/documents/LinesEditor.tsx (the badge of the card) and
 *  src/modules/stock/documents/DocumentForm.tsx (the badge of the tab). */
import { afterEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, screen, waitFor } from '@testing-library/react'
import { LIST, MASTERS, addFirstLine, fakeMasters, renderStock, withPost } from './stockTestKit'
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

async function openNewDocument() {
  fakeMasters(clientMock, MASTERS)
  clientMock.get.mockResolvedValue({ rows: [], next_cursor: null })
  renderStock(`${LIST}/new?kind=receipt`, withPost)
  await screen.findByTestId('document-form')
  await screen.findByTestId('lines-card')
}

describe('the badge of the lines and the count of the toolbar are one number', () => {
  it('a document that was not touched has no line: the badge and the count say 0', async () => {
    await openNewDocument()
    await waitFor(() => expect(count()).not.toBe(''))
    expect(badge()).toBe('0')
    expect(count()).toBe('0 of 1000 lines')
  })

  it('a line the user adds is a line: the badge and the count say 1', async () => {
    await openNewDocument()
    await waitFor(() => expect(count()).not.toBe(''))
    await addFirstLine()
    await waitFor(() => expect(count()).toBe('1 of 1000 lines'))
    expect(badge()).toBe('1')
  })
})
