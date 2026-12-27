// @vitest-environment jsdom
/** T-3630: «добавь позицию ...» appends ONE new line in the web form; every send ends in one visible outcome. */
import { useState } from 'react'
import { afterEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { act, cleanup, fireEvent, render, screen } from '@testing-library/react'
import { IntlProvider } from 'react-intl'
import { VoicePanel } from '../voice/VoicePanel'
import { voiceRu } from '../voice/voiceStrings'
import { emptyForm, emptyLine, type FormState } from '../documents/documentsModel'
import { applyVoiceDraft, VOICE_MAX_LINES } from '../voice/applyVoiceDraft'

expect.extend(jestDomMatchers)
const clientMock = vi.hoisted(() => ({ post: vi.fn() }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))
const rec = vi.hoisted(() => ({ start: vi.fn(), perm: vi.fn() }))
vi.mock('../voice/recorder', async (importOriginal) => ({ ...(await importOriginal<object>()), startRecording: rec.start, queryMicPermission: rec.perm }))

afterEach(() => { cleanup(); vi.resetAllMocks(); localStorage.clear() })
const paint = { id: 'p1', code: 'краска-0364', name: 'Краска', base_unit: 'шт' }
const answer = (status: string, o: object = {}) => ({ kind: 'receipt', items: [paint], quantity: '15', transcript: 'добавь позицию краска-0364 15 штук', lines_version: 1, lines: [{ status }], ...o })
const catalog = { baseUomId: (id: string) => (id === 'p1' || id === 'p2' ? 'u1' : undefined) }
const filled = (n: number): FormState => ({ ...emptyForm('receipt'), lines: Array.from({ length: n }, () => ({ ...emptyLine(), itemId: 'x', quantity: '1', uomId: 'u1' })) })
let current: FormState = emptyForm('receipt')
function Host({ start }: { start?: FormState }) {
  rec.perm.mockResolvedValue('prompt')
  const [form, setForm] = useState<FormState>(start ?? emptyForm('receipt'))
  current = form
  return <IntlProvider locale="ru" messages={voiceRu}><VoicePanel kind="receipt" form={form} onForm={setForm} catalog={catalog} /></IntlProvider>
}
const send = async () => {
  if (!screen.queryByTestId('voice-typed')) fireEvent.click(screen.getByTestId('voice-options'))
  fireEvent.change(screen.getByTestId('voice-typed'), { target: { value: 'добавь позицию краска-0364 15 штук' } })
  fireEvent.click(screen.getByTestId('voice-typed-send'))
  await act(async () => {})
}
const out = () => screen.getByTestId('voice-outcome')

describe('voice adds lines (web)', () => {
  it('appends a NEW line after existing ones, sends the form kind, lists it in the heard lines', async () => {
    clientMock.post.mockResolvedValue(answer('ok')); render(<Host start={filled(1)} />); await send()
    expect(clientMock.post.mock.calls[0]![1]).toMatchObject({ kind: 'receipt' })
    expect(current.lines).toHaveLength(2)
    expect(current.lines[0]!.itemId).toBe('x')
    expect(current.lines[1]).toMatchObject({ itemId: 'p1', quantity: '15', uomId: 'u1' })
    expect(out()).toHaveTextContent('Добавлена строка: краска-0364 Краска × 15')
    expect(screen.getByTestId('voice-lines')).toHaveTextContent('краска-0364 Краска × 15')
    expect(screen.getByTestId('voice-status')).toHaveTextContent('Понято')
  })
  it('a second phrase adds a second line, the list shows both', async () => {
    clientMock.post.mockResolvedValue(answer('ok')); render(<Host />); await send(); await send()
    expect(current.lines.filter((l) => l.itemId === 'p1')).toHaveLength(2)
    expect(screen.getByTestId('voice-lines').querySelectorAll('li')).toHaveLength(2)
  })
  it('ambiguity shows candidates, choosing one appends the line', async () => {
    clientMock.post.mockResolvedValue(answer('choose', { items: [paint, { ...paint, id: 'p2', code: 'краска-0365' }] })); render(<Host start={filled(1)} />); await send()
    expect(current.lines).toHaveLength(1)
    fireEvent.click(screen.getByText('краска-0365 Краска'))
    expect(current.lines[1]).toMatchObject({ itemId: 'p2', quantity: '15' })
    expect(out()).toHaveTextContent('Добавлена строка')
  })
  it('the 10-line cap refuses with the reason and changes nothing', async () => {
    clientMock.post.mockResolvedValue(answer('ok')); render(<Host start={filled(VOICE_MAX_LINES)} />); await send()
    expect(current.lines).toHaveLength(VOICE_MAX_LINES)
    expect(out()).toHaveTextContent('максимальное число строк')
    expect(screen.getByTestId('voice-status')).toHaveTextContent('Ничего не понято')
  })
  it('not found and no quantity end in a visible reason, nothing added', async () => {
    clientMock.post.mockResolvedValue(answer('not_found', { items: [] })); render(<Host />); await send()
    expect(out()).toHaveTextContent('не найден'); expect(current.lines[0]!.itemId).toBe('')
    clientMock.post.mockResolvedValue(answer('no_quantity', { quantity: null })); await send()
    expect(out()).toHaveTextContent('Назовите ещё количество'); expect(current.lines[0]!.itemId).toBe('')
  })
  it('a refusal of the server is shown too, never a silent send', async () => {
    clientMock.post.mockRejectedValue({ status: 422 }); render(<Host />); await send()
    expect(screen.getByTestId('voice-status')).toHaveTextContent('не удался')
  })
  it('never touches the place or the header fields', () => {
    const typed = { ...emptyForm('receipt'), locationId: 'mine', responsibleId: 'r' }
    const r = applyVoiceDraft(typed, { kind: 'receipt', items: [paint as never], location: { id: 'l1', code: 'A', name: 'A' }, quantity: '3', lineStatus: 'ok' }, { ...catalog, hasPlace: () => true })
    expect(r.form).toMatchObject({ locationId: 'mine', responsibleId: 'r' }); expect(r.outcome.status).toBe('line_added')
  })
})
