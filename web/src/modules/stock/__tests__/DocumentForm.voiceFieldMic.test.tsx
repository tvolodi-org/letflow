// @vitest-environment jsdom
/** REQ-946 part 1 (GUI audit F19): the microphone of a picker sits inside the box of its own field and its name names the field.
 *  Covers src/modules/stock/voice/FieldMic.tsx, documents/DocumentForm.tsx, documents/SideGroup.tsx and ui/Select.tsx. */
import { afterEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { act, cleanup, fireEvent, screen } from '@testing-library/react'
import { fakeMasters, LIST, renderStock, withAtom, withPost } from './stockTestKit'
import { useUiLocaleStore, type UiLocale } from '@/i18n/uiLocaleStore'

expect.extend(jestDomMatchers)
vi.mock('@/auth/AuthContext', () => ({ useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid-stock' }, isAuthenticated: true }) }))
const clientMock = vi.hoisted(() => ({ post: vi.fn(), patch: vi.fn(), get: vi.fn(), put: vi.fn(), delete: vi.fn(), postWithHeaders: vi.fn() }))
const fake = vi.hoisted(() => ({ start: vi.fn(), permission: vi.fn() }))
vi.mock('../voice/recorder', async (original) => ({ ...await original<object>(), startRecording: fake.start, queryMicPermission: fake.permission }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))
afterEach(() => { cleanup(); vi.resetAllMocks(); localStorage.clear(); useUiLocaleStore.setState({ choice: null }) })

async function open(kind: string, locale: UiLocale = 'en', atoms = withPost) {
  fake.permission.mockResolvedValue('prompt')
  fakeMasters(clientMock)
  clientMock.get.mockResolvedValue({ rows: [], next_cursor: null })
  useUiLocaleStore.setState({ choice: locale })
  renderStock(`${LIST}/new?kind=${kind}`, atoms)
  await screen.findByTestId('document-form')
}
const box = (el: HTMLElement) => el.closest('.lf-control')

/** The control of the field a microphone belongs to: REQ-965 made the pickers of the family the shared
 *  search-and-choose field, whose control is a combobox input; the note is the one field of the family
 *  that stays a textarea. */
const CONTROL: Record<string, string> = {
  location: 'input[role="combobox"]',
  responsible: 'input[role="combobox"]',
  org_unit: 'input[role="combobox"]',
  supplier: 'input[role="combobox"]',
  note: 'textarea',
}

describe('the microphone sits inside the box of its field', () => {
  it.each(['location', 'responsible', 'org_unit', 'supplier', 'note'])('AC2 field-mic-%s-btn is in the lf-control box and the wrapper is not its ancestor', async (target) => {
    await open('receipt')
    const btn = screen.getByTestId(`field-mic-${target}-btn`)
    expect(box(btn)).not.toBeNull()
    expect(btn.closest('[data-testid="field-mic-' + target + '"]')).toBeNull()
    // REQ-965: the pickers of the family are the shared picker, whose control is a combobox input.
    expect(box(btn)!.querySelector(CONTROL[target])).not.toBeNull()
  })
  it('AC2 the button is the last element inside the box', async () => {
    await open('receipt')
    const b = box(screen.getByTestId('field-mic-location-btn'))!
    expect(b.lastElementChild).toHaveClass('lf-trail')
    expect(b.lastElementChild!.contains(screen.getByTestId('field-mic-location-btn'))).toBe(true)
  })
  it('AC2 the block under the field draws nothing when nothing was said, and holds status after a phrase', async () => {
    await open('receipt')
    expect(screen.queryByTestId('field-mic-location')).not.toBeInTheDocument()
    fake.start.mockResolvedValue({ stop: vi.fn().mockResolvedValue(new Blob(['v'])), cancel: vi.fn() })
    clientMock.post.mockResolvedValue({ transcript: 'zzz', match: 'none', candidates: [] })
    const btn = screen.getByTestId('field-mic-location-btn')
    fireEvent.click(btn); await act(async () => {})
    fireEvent.click(btn); await act(async () => {})
    const blk = screen.getByTestId('field-mic-location')
    expect(blk).toContainElement(screen.getByTestId('field-mic-msg'))
    expect(box(blk)).toBeNull()
  })
  it('AC2 the undo of the note is under the textarea, not over the text', async () => {
    await open('receipt')
    fake.start.mockResolvedValue({ stop: vi.fn().mockResolvedValue(new Blob(['v'])), cancel: vi.fn() })
    clientMock.post.mockResolvedValue({ transcript: 'hello', match: 'none', candidates: [] })
    const btn = screen.getByTestId('field-mic-note-btn')
    fireEvent.click(btn); await act(async () => {})
    fireEvent.click(btn); await act(async () => {})
    const undo = screen.getByTestId('field-mic-note-undo')
    expect(box(undo)).toBeNull()
    expect(screen.getByTestId('field-mic-note')).toContainElement(undo)
  })
  it.each([['en', 'Say the Location'], ['ru', 'Сказать «Место хранения»'], ['kk', '']] as const)('AC4 the name of the button names the field in %s', async (loc, want) => {
    await open('receipt', loc)
    const name = screen.getByTestId('field-mic-location-btn').getAttribute('aria-label')!
    if (want) expect(name.toLowerCase()).toContain(want.toLowerCase().slice(0, 8))
    else expect(name).toMatch(/айту$/)
    expect(name).not.toBe('Say it')
  })
  it('AC6 two-side form: every side has its own buttons', async () => {
    await open('transfer')
    for (const side of ['from', 'to']) {
      const s = screen.getByTestId(`side-${side}`)
      for (const t of ['location', 'responsible', 'org_unit']) {
        const btn = s.querySelector(`[data-testid="field-mic-${t}-btn"]`) as HTMLElement
        expect(btn).not.toBeNull()
        expect(box(btn)).not.toBeNull()
      }
    }
  })
  it('AC7 without StockPost no microphone at all', async () => {
    fakeMasters(clientMock); renderStock(`${LIST}/new?kind=receipt`, withAtom)
    await act(async () => {})
    expect(document.querySelector('[data-testid^="field-mic-"]')).toBeNull()
  })
})
