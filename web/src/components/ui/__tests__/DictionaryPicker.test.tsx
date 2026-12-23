// @vitest-environment jsdom
/**
 * T-4774 component tests of DictionaryPicker (reference dictionaries, slice 2). IDs: DP-1 search by name or code,
 * DP-2 pick stores the CODE, DP-3 clear, DP-4 a hidden value stays visible, DP-5 the empty-result sentence,
 * DP-6 keyboard, DP-7 allowUnmatched, DP-8 the name follows the UI language, DP-9 the popup is the system's
 * reference popup (one listbox, the rows of the system), DP-10 the field is a search field, DP-11 the clear
 * action is the shared icon button. Fake window.fetch; real react-query.
 *
 * T-5085: DP-12 the display of a reference is the NAME first and the code after it (the design system,
 * rule 17: the name of a reference before its code; a dictionary code is not a code people type).
 */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'

expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', async (importOriginal) => {
  const actual = await importOriginal<typeof import('@/auth/AuthContext')>()
  return {
    ...actual,
    useAuth: () => ({
      session: { token: 'h.' + btoa(JSON.stringify({ sub: 'u' })) + '.s', display_name: 'U', loginSource: 'oidc' as const, tenant_slug: null, tenant_display_name: null, tenant_id: 'tenant-1', tenant_type: null },
      isAuthenticated: true, isLoading: false, loginSource: 'oidc' as const, login: vi.fn(), logout: vi.fn(), setSession: vi.fn(),
    }),
  }
})

import { DictionaryPicker } from '../DictionaryPicker'
import { useUiLocaleStore } from '@/i18n/uiLocaleStore'
import type { DictionaryValue } from '@/api/dictionaries'

const V = (code: string, kk: string, ru: string, en: string, active = true): DictionaryValue => ({
  dictionary: 'countries', code, names: { kk, ru, en }, origin: 'system', active, sort: 10, version: 1,
})
const ACTIVE = [V('KZ', 'Қазақстан', 'Казахстан', 'Kazakhstan'), V('RU', 'Ресей', 'Россия', 'Russia'), V('TR', 'Түркия', 'Турция', 'Turkey')]
const HIDDEN = V('XX', 'Жасырын', 'Скрытая', 'Hidden land', false)
let urls: string[]

function json(status: number, body: unknown): Response {
  return new Response(JSON.stringify(body), { status, headers: { 'Content-Type': 'application/json' } })
}

beforeEach(() => {
  urls = []
  useUiLocaleStore.getState().setLocale('en')
  vi.spyOn(window, 'fetch').mockImplementation(async (input) => {
    const url = typeof input === 'string' ? input : (input as Request).url
    urls.push(url)
    if (url.endsWith('/api/v1/dictionaries/countries')) return json(200, { items: ACTIVE })
    if (url.endsWith('/countries/XX')) return json(200, HIDDEN)
    return json(404, { status: 404, title: 'Not Found' })
  })
})
afterEach(() => {
  cleanup()
  vi.restoreAllMocks()
})

function Harness({ initial = null, allowUnmatched = false, onChange }: { initial?: string | null; allowUnmatched?: boolean; onChange?: (c: string | null) => void }) {
  const qc = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  return (
    <QueryClientProvider client={qc}>
      <Wrapper initial={initial} allowUnmatched={allowUnmatched} onChange={onChange} />
    </QueryClientProvider>
  )
}
import { useState } from 'react'
function Wrapper({ initial, allowUnmatched, onChange }: { initial: string | null; allowUnmatched: boolean; onChange?: (c: string | null) => void }) {
  const [value, setValue] = useState<string | null>(initial)
  return (
    <>
      <DictionaryPicker dictionary="countries" label="Country" value={value} allowUnmatched={allowUnmatched}
        onChange={(c) => { setValue(c); onChange?.(c) }} />
      <output data-testid="stored">{value ?? ''}</output>
    </>
  )
}
const input = () => screen.getByTestId('dictionary-picker-input') as HTMLInputElement

describe('DP-1 search', () => {
  it('finds a value by its name in any language and by its code', async () => {
    render(<Harness />)
    fireEvent.focus(input())
    expect(await screen.findByTestId('dictionary-picker-option-KZ')).toBeInTheDocument()
    fireEvent.change(input(), { target: { value: 'россия' } })
    expect(screen.getByTestId('dictionary-picker-option-RU')).toBeInTheDocument()
    expect(screen.queryByTestId('dictionary-picker-option-KZ')).toBeNull()
    fireEvent.change(input(), { target: { value: 'tr' } })
    expect(screen.getByTestId('dictionary-picker-option-TR')).toBeInTheDocument()
  })
})

describe('DP-2 pick', () => {
  it('stores the CODE and shows the reference', async () => {
    const seen: Array<string | null> = []
    render(<Harness onChange={(c) => seen.push(c)} />)
    fireEvent.focus(input())
    fireEvent.click(await screen.findByTestId('dictionary-picker-option-KZ'))
    expect(seen).toEqual(['KZ'])
    expect(screen.getByTestId('stored')).toHaveTextContent('KZ')
    await waitFor(() => expect(input().value).toBe('Kazakhstan – KZ'))
  })
})

describe('DP-3 clear', () => {
  it('clears the value to null', async () => {
    const seen: Array<string | null> = []
    render(<Harness initial="KZ" onChange={(c) => seen.push(c)} />)
    await waitFor(() => expect(input().value).toBe('Kazakhstan – KZ'))
    fireEvent.click(screen.getByTestId('dictionary-picker-clear'))
    expect(seen).toEqual([null])
    expect(input().value).toBe('')
    expect(screen.queryByTestId('dictionary-picker-clear')).toBeNull()
  })
})

describe('DP-4 a hidden value stays visible', () => {
  it('reads the value by code and shows it with the hidden mark', async () => {
    render(<Harness initial="XX" />)
    await waitFor(() => expect(input().value).toBe('Hidden land – XX (hidden)'))
    expect(urls.some((u) => u.endsWith('/countries/XX'))).toBe(true)
  })
})

describe('DP-5 empty result', () => {
  it('says that nothing was found', async () => {
    render(<Harness />)
    fireEvent.focus(input())
    await screen.findByTestId('dictionary-picker-option-KZ')
    fireEvent.change(input(), { target: { value: 'zzzz' } })
    expect(screen.getByTestId('dictionary-picker-empty')).toHaveTextContent('Nothing found for this search.')
  })
})

describe('DP-6 keyboard', () => {
  it('moves with the arrows, picks with Enter and closes with Escape', async () => {
    render(<Harness />)
    fireEvent.focus(input())
    await screen.findByTestId('dictionary-picker-option-KZ')
    fireEvent.keyDown(input(), { key: 'ArrowDown' })
    fireEvent.keyDown(input(), { key: 'Enter' })
    expect(screen.getByTestId('stored')).toHaveTextContent('RU')
    fireEvent.focus(input())
    fireEvent.change(input(), { target: { value: 'k' } })
    fireEvent.keyDown(input(), { key: 'Escape' })
    expect(screen.queryByTestId('dictionary-picker-list')).toBeNull()
    expect(screen.getByTestId('stored')).toHaveTextContent('RU')
  })
})

describe('DP-7 allowUnmatched', () => {
  it('shows an old free-text value that matches no code', async () => {
    render(<Harness initial="Kazakhstan, old text" allowUnmatched />)
    await waitFor(() => expect(input().value).toBe('unmatched: Kazakhstan, old text'))
    expect(input()).toHaveAttribute('data-unmatched', 'true')
    expect(screen.getByTestId('stored')).toHaveTextContent('Kazakhstan, old text')
  })

  it('shows nothing for an unknown value without allowUnmatched', async () => {
    render(<Harness initial="nowhere" />)
    await waitFor(() => expect(urls.some((u) => u.endsWith('/countries/nowhere'))).toBe(true))
    expect(input().value).toBe('')
  })
})

describe('DP-8 the UI language', () => {
  it('shows the name in Russian and in Kazakh', async () => {
    useUiLocaleStore.getState().setLocale('ru')
    const { unmount } = render(<Harness initial="KZ" />)
    await waitFor(() => expect(input().value).toBe('Казахстан – KZ'))
    unmount()
    useUiLocaleStore.getState().setLocale('kk')
    render(<Harness initial="KZ" />)
    await waitFor(() => expect(input().value).toBe('Қазақстан – KZ'))
  })
})

describe('DP-9 the popup is the system\'s reference popup', () => {
  it('is one listbox whose rows are the rows of the system', async () => {
    render(<Harness />)
    fireEvent.focus(input())
    await screen.findByTestId('dictionary-picker-option-KZ')

    const listbox = screen.getByRole('listbox')
    expect(listbox).toHaveClass('lf-ref-pop')
    // The listbox is not buried in a menu: the options are its own children.
    expect(listbox.querySelectorAll('[role="option"]').length).toBe(3)
    expect(document.querySelectorAll('[role="menu"]').length).toBe(0)

    const row = screen.getByTestId('dictionary-picker-option-KZ')
    expect(row).toHaveClass('lf-ref-opt')
    expect(row.querySelector('.lf-ref__code')).toHaveTextContent('KZ')
    expect(row.querySelector('.lf-ref__title')).toHaveTextContent('Kazakhstan')
  })

  it('marks the row the arrow keys moved to', async () => {
    render(<Harness />)
    fireEvent.focus(input())
    await screen.findByTestId('dictionary-picker-option-KZ')
    expect(screen.getByTestId('dictionary-picker-option-KZ')).toHaveClass('is-active')
    fireEvent.keyDown(input(), { key: 'ArrowDown' })
    expect(screen.getByTestId('dictionary-picker-option-RU')).toHaveClass('is-active')
    expect(screen.getByTestId('dictionary-picker-option-KZ')).not.toHaveClass('is-active')
  })
})

describe('DP-10 the field is a search field', () => {
  it('clears the shown value on focus and takes the typed term', async () => {
    render(<Harness initial="KZ" />)
    await waitFor(() => expect(input().value).toBe('Kazakhstan – KZ'))
    fireEvent.focus(input())
    expect(input().value).toBe('')
    fireEvent.change(input(), { target: { value: 'kaz' } })
    expect(input().value).toBe('kaz')
  })
})

describe('DP-11 the clear action', () => {
  it('is the shared small icon button', async () => {
    render(<Harness initial="KZ" />)
    await waitFor(() => expect(input().value).toBe('Kazakhstan – KZ'))
    const clear = screen.getByTestId('dictionary-picker-clear')
    expect(clear).toHaveClass('lf-btn', 'lf-btn--ghost', 'lf-btn--s', 'lf-btn--icon')
    expect(clear).toHaveAttribute('aria-label', 'Clear the value')
  })
})

describe('DP-12 the display of a reference', () => {
  it('shows the NAME of the value first and its code after it (the design system, rule 17)', async () => {
    render(<Harness initial="KZ" />)
    await waitFor(() => expect(input().value).toBe('Kazakhstan – KZ'))
    // The name comes before the code: the officer reads the name, the code is the secondary part.
    expect(input().value.indexOf('Kazakhstan')).toBeLessThan(input().value.indexOf(' – '))
  })

  it('shows the name before the code in the row of the list, and the code in the mono style of the system', async () => {
    render(<Harness />)
    fireEvent.focus(input())
    const row = await screen.findByTestId('dictionary-picker-option-KZ')
    const title = row.querySelector('.lf-ref__title')
    const code = row.querySelector('.lf-ref__code')
    expect(title?.textContent).toBe('Kazakhstan')
    expect(code?.textContent).toBe('KZ')
    // The name comes before the code in the row of the list.
    const follows = title && code ? title.compareDocumentPosition(code) & Node.DOCUMENT_POSITION_FOLLOWING : 0
    expect(follows).toBeTruthy()
  })
})
