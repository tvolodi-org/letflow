// @vitest-environment jsdom
/** T-3670: the typed phrase, "I heard", the fill of the form from the draft, wrong_kind and the A7 fallback. */
import { useState } from 'react'
import { afterEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { act, cleanup, fireEvent, render, screen } from '@testing-library/react'
import { IntlProvider } from 'react-intl'
import { VoicePanel } from '../voice/VoicePanel'
import { voiceBrowser, voiceEn, voiceKk, voiceRu } from '../voice/voiceStrings'
import { MemoryRouter } from 'react-router-dom'
import { emptyForm, type DocKind, type FormState } from '../documents/documentsModel'
import { applyVoiceDraft } from '../voice/applyVoiceDraft'
import { MicError } from '../voice/recorder'

expect.extend(jestDomMatchers)
const clientMock = vi.hoisted(() => ({ post: vi.fn() }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))
const rec = vi.hoisted(() => ({ start: vi.fn(), perm: vi.fn() }))
vi.mock('../voice/recorder', async (importOriginal) => ({ ...(await importOriginal<object>()), startRecording: rec.start, queryMicPermission: rec.perm }))

afterEach(() => { cleanup(); vi.resetAllMocks(); localStorage.clear() })
const msgs = { ...voiceRu, 'stock.doc.kind.receipt': 'Приход', 'stock.doc.kind.issue': 'Расход' }
const answer = (o: object = {}) => ({ kind: 'receipt', items: [{ id: 'i1', code: 'B8', name: 'Bolt', base_unit: 'pcs' }], quantity: '5', transcript: 'болт пять', ...o })
let current: FormState = emptyForm('receipt')
const catalog = { baseUomId: (id: string) => (id === 'i1' ? 'u1' : undefined), hasPlace: (id: string) => id === 'l1' }
function Host({ kind = 'receipt', typedRef }: { kind?: string; typedRef?: FormState }) {
  const [form, setForm] = useState<FormState>(typedRef ?? emptyForm(kind as DocKind))
  current = form
  return <MemoryRouter><IntlProvider locale="ru" messages={msgs}><VoicePanel kind={kind} form={form} onForm={setForm} catalog={catalog} /></IntlProvider></MemoryRouter>
}
const send = async (text = 'x') => {
  if (!screen.queryByTestId('voice-typed')) fireEvent.click(screen.getByTestId('voice-options'))
  fireEvent.change(screen.getByTestId('voice-typed'), { target: { value: text } })
  fireEvent.click(screen.getByTestId('voice-typed-send'))
  await act(async () => {})
}
const setup = () => { rec.perm.mockResolvedValue('prompt') }
const out = () => screen.getByTestId('voice-outcome')

describe('voice panel piece 2', () => {
  it('a typed phrase goes to draft-text, fills the form and shows what was heard', async () => {
    setup(); clientMock.post.mockResolvedValue(answer({ location: { id: 'l1', code: 'A1', name: 'Shelf' } })); render(<Host />)
    await send('болт пять')
    expect(clientMock.post.mock.calls[0]![0]).toMatch(/\/voice\/draft-text$/)
    expect(clientMock.post.mock.calls[0]![1]).toEqual({ text: 'болт пять', lang: 'ru', kind: 'receipt' })
    expect(current.lines[0]).toMatchObject({ itemId: 'i1', uomId: 'u1', quantity: '5' })
    expect(current.locationId).toBe('l1')
    expect(screen.getByTestId('voice-heard')).toHaveTextContent('болт пять')
    expect(out()).toHaveTextContent('Форма заполнена')
  })
  it('typed submit and language are disabled while listening', async () => {
    setup(); rec.start.mockResolvedValue({ stop: vi.fn(), cancel: vi.fn() }); render(<Host />)
    fireEvent.click(screen.getByTestId('voice-options')); fireEvent.change(screen.getByTestId('voice-typed'), { target: { value: 'x' } })
    fireEvent.click(screen.getByTestId('voice-speak')); await act(async () => {})
    expect(screen.getByTestId('voice-typed-send')).toBeDisabled()
    expect(screen.getByTestId('voice-lang-kk')).toBeDisabled()
  })
  it('a recorded phrase fills the form too', async () => {
    setup(); rec.start.mockResolvedValue({ stop: vi.fn().mockResolvedValue(new Blob(['v'], { type: 'audio/webm' })), cancel: vi.fn() })
    clientMock.post.mockResolvedValue(answer()); render(<Host />)
    fireEvent.click(screen.getByTestId('voice-speak')); await act(async () => {})
    fireEvent.click(screen.getByTestId('voice-stop')); await act(async () => {})
    expect(current.lines[0]).toMatchObject({ itemId: 'i1', quantity: '5' })
  })
  it('never replaces what the user typed, never touches department, responsible or date', async () => {
    setup(); clientMock.post.mockResolvedValue(answer({ location: { id: 'l1', code: 'A1', name: 'S' } }))
    const typed = { ...emptyForm('receipt'), locationId: 'mine', orgUnitId: 'ou', responsibleId: 'r', date: '2026-01-02' }
    render(<Host typedRef={typed} />); await send()
    expect(current).toMatchObject({ locationId: 'mine', orgUnitId: 'ou', responsibleId: 'r', date: '2026-01-02' })
  })
  it('wrong_kind names a kind with a catalog text', async () => {
    setup(); clientMock.post.mockResolvedValue(answer({ kind: 'issue' })); render(<Host />); await send()
    expect(out()).toHaveTextContent('Расход'); expect(out()).toHaveTextContent('Ничего не изменено')
    expect(current.lines[0]!.itemId).toBe('')
  })
  it.each([['unknown', 'не распознан'], ['count', 'пересчёт']])('wrong_kind %s has a plain text, never a raw id', async (kind, word) => {
    setup(); clientMock.post.mockResolvedValue(answer({ kind, items: [] })); render(<Host />); await send()
    expect(out()).toHaveTextContent(word); expect(screen.getByTestId('voice-panel').textContent).not.toContain('stock.')
  })
  it('A7: an unknown item and a place outside the lists are named by code, nothing set', async () => {
    setup(); clientMock.post.mockResolvedValue(answer({ items: [{ id: 'i9', code: 'ZZ', name: 'Z', base_unit: 'kg' }], location: { id: 'l9', code: 'A9', name: 'S' } }))
    render(<Host />); await send()
    expect(out()).toHaveTextContent('ZZ'); expect(screen.getByTestId('voice-place-by-hand')).toHaveTextContent('A9')
    expect(current.lines[0]!.uomId).toBe(''); expect(current.locationId).toBe('')
  })
  it('several items: choose one fills the line', async () => {
    setup(); clientMock.post.mockResolvedValue(answer({ items: [{ id: 'i1', code: 'B8', name: 'Bolt', base_unit: 'pcs' }, { id: 'i2', code: 'B9', name: 'Nut', base_unit: 'pcs' }] }))
    render(<Host />); await send()
    expect(current.lines[0]!.itemId).toBe(''); fireEvent.click(screen.getByText('B8 Bolt'))
    expect(current.lines[0]).toMatchObject({ itemId: 'i1', quantity: '5' })
  })
  it('model off applies nothing', async () => {
    setup(); clientMock.post.mockResolvedValue(answer({ notice: 'llm_off' })); render(<Host />); await send()
    expect(current.lines[0]!.itemId).toBe(''); expect(screen.getByTestId('voice-status')).toHaveTextContent('не разобрана')
  })
  it('the example follows the form kind and the phrase language', () => {
    setup(); render(<Host kind="issue" />); fireEvent.click(screen.getByTestId('voice-options'))
    expect(screen.getByTestId('voice-hint')).toHaveTextContent('со места RA12')
    fireEvent.click(screen.getByTestId('voice-lang-kk'))
    expect(screen.getByTestId('voice-hint')).toHaveTextContent('RA12 орнынан')
  })
  it.each([['receipt', 'место RA12, позиция краска-0364 15 штук'], ['write_off', 'позиция краска-0364 2 штуки'], ['count', 'место RA12, позиция краска-0364']])('the %s hint has an example without the kind word', (kind, text) => {
    setup(); render(<Host kind={kind} />); fireEvent.click(screen.getByTestId('voice-options'))
    const hint = screen.getByTestId('voice-hint')
    expect(hint).toHaveTextContent(text); expect(hint).not.toHaveTextContent(/приход|расход|списание|пересчёт/)
    expect(screen.queryByTestId('voice-help-link')).not.toBeInTheDocument()
  })
  it.each([['Mozilla/5.0 Chrome/120 Safari/537', 'chrome'], ['Mozilla/5.0 Edg/120 Chrome/120 Safari/537', 'chrome'], ['Mozilla/5.0 Version/17 Safari/605', 'safari'], ['Mozilla/5.0 Firefox/121', 'firefox'], ['curl', 'other']])('browser %s -> %s', (ua, family) => {
    expect(voiceBrowser(ua)).toBe(family)
  })
  it('every browser fix text exists in ru, en and kk', () => {
    for (const k of ['chrome', 'safari', 'firefox', 'other']) for (const m of [voiceRu, voiceEn, voiceKk]) expect(m[`stock.voice.fix.${k}`]).toBeTruthy()
  })
  it('a late answer after Cancel changes nothing', async () => {
    setup(); let late!: (v: unknown) => void; clientMock.post.mockReturnValue(new Promise((r) => { late = r })); render(<Host />)
    await send(); fireEvent.click(screen.getByTestId('voice-cancel')); await act(async () => late(answer()))
    expect(current.lines[0]!.itemId).toBe(''); expect(screen.queryByTestId('voice-outcome')).not.toBeInTheDocument()
    expect(screen.getByTestId('voice-heard')).not.toHaveTextContent('болт')
  })
  it.each([[413, 'слишком длинная'], [503, 'отключён'], [422, 'не удался']])('typed refusal %s keeps the form', async (status, words) => {
    setup(); clientMock.post.mockRejectedValue({ status }); render(<Host />); await send()
    expect(screen.getByTestId('voice-status')).toHaveTextContent(words); expect(current.lines[0]!.itemId).toBe('')
  })
  it('microphone error does not touch the typed phrase', async () => {
    setup(); rec.start.mockRejectedValue(new MicError('unavailable')); render(<Host />)
    fireEvent.click(screen.getByTestId('voice-options')); fireEvent.change(screen.getByTestId('voice-typed'), { target: { value: 'keep' } })
    fireEvent.click(screen.getByTestId('voice-speak')); await act(async () => {})
    expect(screen.getByTestId('voice-typed')).toHaveValue('keep')
  })
})
it('a place outside the picker is not set and is not reported as filled', () => {
  const r = applyVoiceDraft(emptyForm('receipt'), { kind: 'receipt', items: [], location: { id: 'L9', code: 'L9', name: 'P' } }, { baseUomId: () => undefined, hasPlace: () => false })
  expect(r.form.locationId).toBe(''); expect(r.missingPlaces).toHaveLength(1); expect(r.outcome.status).toBe('nothing')
})
