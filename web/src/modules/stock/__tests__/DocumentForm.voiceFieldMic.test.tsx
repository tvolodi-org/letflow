// @vitest-environment jsdom
/** REQ-946 part 1 (GUI audit F19): the microphone of a picker sits inside the box of its own field and its name names the field.
 *  Covers src/modules/stock/voice/FieldMic.tsx, documents/DocumentForm.tsx, documents/SideGroup.tsx and ui/Select.tsx.
 *  REQ-965 criterion 7 (AC8): the microphone still picks the same record, because the value a picker stores is
 *  the id of the record. */
import { afterEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { act, cleanup, fireEvent, screen, waitFor, within } from '@testing-library/react'
import { DOCS, LIST, MASTERS, addFirstLine, fakeMasters, pickItem, rec, renderStock, stockDoc, withAtom, withPost } from './stockTestKit'
import { useUiLocaleStore, type UiLocale } from '@/i18n/uiLocaleStore'

expect.extend(jestDomMatchers)
vi.mock('@/auth/AuthContext', () => ({ useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid-stock' }, isAuthenticated: true }) }))
const clientMock = vi.hoisted(() => ({ post: vi.fn(), patch: vi.fn(), get: vi.fn(), put: vi.fn(), delete: vi.fn(), postWithHeaders: vi.fn() }))
const fake = vi.hoisted(() => ({ start: vi.fn(), permission: vi.fn() }))
vi.mock('../voice/recorder', async (original) => ({ ...await original<object>(), startRecording: fake.start, queryMicPermission: fake.permission }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))
afterEach(() => { cleanup(); vi.resetAllMocks(); localStorage.clear(); useUiLocaleStore.setState({ choice: null }) })

type Masters = NonNullable<Parameters<typeof fakeMasters>[1]>

async function open(kind: string, locale: UiLocale = 'en', atoms = withPost, data: Masters = MASTERS) {
  fake.permission.mockResolvedValue('prompt')
  fakeMasters(clientMock, data)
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
  it.each([['en', 'Say the Storage place'], ['ru', 'Сказать «Место хранения»'], ['kk', '']] as const)('AC4 the name of the button names the field in %s', async (loc, want) => {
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

/** REQ-965 criterion 7: the microphone of the family still picks the same record. The microphone picks an option
 *  by its value and the value of the pickers of the stock screens is the id of the record, which REQ-965 does not
 *  change: the field shows the display of the record and the form keeps its id. */
describe('the microphone picks the record of the id', () => {
  const TRANSCRIBE = '/api/v1/modules/stock/voice/transcribe'
  /** Two records of every kind, so that the microphone changes what the field holds. */
  const TWO: Masters = {
    ...MASTERS,
    org_unit: [rec('u1', { name: 'Main store', code: 'MS' }), rec('u2', { name: 'Annex', code: 'AN' })],
    location_node: [rec('l1', { name: 'Shelf A', code: 'RACK-01' }), rec('l2', { name: 'Shelf B', code: 'RACK-02' })],
    org_employee: [rec('e1', { full_name: 'Aigul B.', code: 'E-1' }), rec('e2', { full_name: 'Marat K.', code: 'E-2' })],
  }
  /** The answer of the server for one field: one exact match, as the voice route answers it. The name of the
   *  constant is not a role name: the built-in role names live in web/src/auth/access only (the guard
   *  web/tests/guards/no-role-literals.spec.ts). */
  const VOICE_MATCH: Record<string, { id: string; code: string; name: string }> = {
    org_unit: { id: 'u2', code: 'AN', name: 'Annex' },
    location: { id: 'l2', code: 'RACK-02', name: 'Shelf B' },
    responsible: { id: 'e2', code: 'E-2', name: 'Marat K.' },
  }
  const formEl = () => screen.getByTestId('document-form')
  const form = () => within(formEl())
  /** One phrase into one field: the first tap starts the recording, the second sends it. The block of the
   *  microphone is the sign that the chain of the recording is over (the microphone says what it picked). */
  const speak = async (target: string) => {
    const btn = screen.getByTestId(`field-mic-${target}-btn`)
    fireEvent.click(btn); await act(async () => {})
    fireEvent.click(btn); await act(async () => {})
    await screen.findByTestId(`field-mic-${target}`, {}, { timeout: 10_000 })
  }
  /** The microphone looks the record up in the list of the picker, so the list has to be loaded before it runs.
   *  The list of a picker is drawn only while the picker is open: the test opens it, waits for the record and
   *  closes it again (the field goes back to the display of the record it holds). */
  const waitList = async (picker: string, value: string) => {
    const input = formEl().querySelector<HTMLInputElement>(`[data-testid="${picker}-input"]`)!
    fireEvent.focus(input)
    await screen.findByTestId(`${picker}-option-${value}`, {}, { timeout: 10_000 })
    fireEvent.focusOut(input)
  }

  it('AC8 the microphone of the department, of the place and of the responsible picks the record, and the form keeps its id', async () => {
    await open('receipt', 'en', withPost, TWO)
    // The voice route answers the field it is asked about; every other call is the query of a list.
    const masters = clientMock.post.getMockImplementation()!
    clientMock.post.mockImplementation(async (p: string, b: unknown) => {
      if (p === TRANSCRIBE) {
        const target = (b as FormData).get('target') as string
        return { transcript: 'the phrase', match: 'code', candidates: [VOICE_MATCH[target]!] }
      }
      return masters(p, b as Record<string, unknown>)
    })
    clientMock.postWithHeaders.mockResolvedValue(stockDoc({ id: 'dn' }))
    fake.start.mockResolvedValue({ stop: vi.fn().mockResolvedValue(new Blob(['v'])), cancel: vi.fn() })
    // The lists of the three pickers are loaded before the microphone runs (it looks the record up in them).
    await waitList('stock-picker-org-unit', 'u2')
    await waitList('stock-picker-location', 'l2')
    await waitList('stock-picker-responsible', 'e2')
    // The department: the microphone picks the second department, the field shows its display (CODE - Title).
    await speak('org_unit')
    await waitFor(() => expect(form().getByLabelText('Department')).toHaveValue('AN – Annex'), { timeout: 5000 })
    // The place: the name first, the code small.
    await speak('location')
    await waitFor(() => expect(form().getByLabelText('Storage place')).toHaveValue('Shelf B – RACK-02'), { timeout: 5000 })
    // The responsible: the same rule.
    await speak('responsible')
    await waitFor(() => expect(form().getByLabelText('Responsible')).toHaveValue('Marat K. – E-2'), { timeout: 5000 })
    // The value that is stored is the id of the record, never the word of the display.
    fireEvent.change(form().getByLabelText('Event time, date'), { target: { value: '2026-11-04' } })
    fireEvent.change(form().getByLabelText('Event time, time'), { target: { value: '10:00' } })
    const row = await addFirstLine()
    await pickItem(row, 'i1')
    fireEvent.change(within(row).getByLabelText('Quantity'), { target: { value: '2' } })
    fireEvent.click(screen.getByRole('button', { name: 'Save draft' }))
    await waitFor(() => expect(clientMock.postWithHeaders.mock.calls.filter(([p]: string[]) => p === DOCS)).toHaveLength(1))
    expect(clientMock.postWithHeaders.mock.calls.find(([p]: string[]) => p === DOCS)?.[1]).toMatchObject({
      org_unit_id: 'u2', location_id: 'l2', responsible_id: 'e2',
    })
  })
})
