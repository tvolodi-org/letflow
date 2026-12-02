// @vitest-environment jsdom
/** T-3563: the voice panel of the stock document form (recorder and network mocked); the PWA hint of T-3526 is gone. */
import { afterEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, screen, waitFor } from '@testing-library/react'
import { useUiLocaleStore, type UiLocale } from '@/i18n/uiLocaleStore'
import { fixTextId } from '../voice/VoicePanel'
import { applyVoiceDraft } from '../voice/applyVoiceDraft'
import { emptyForm } from '../documents/documentsModel'
import { MicError } from '../voice/recorder'
import { LIST, fakeMasters, renderStock, withAtom, withPost } from './stockTestKit'

expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid-stock' }, isAuthenticated: true }),
}))
const clientMock = vi.hoisted(() => ({ post: vi.fn(), patch: vi.fn(), get: vi.fn(), put: vi.fn(), delete: vi.fn(), postWithHeaders: vi.fn() }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))
const rec = vi.hoisted(() => ({ start: vi.fn(), perm: vi.fn() }))
vi.mock('../voice/recorder', async (importOriginal) => ({
  ...(await importOriginal<object>()),
  startRecording: rec.start,
  queryMicPermission: rec.perm,
}))

afterEach(() => {
  cleanup()
  rec.start.mockReset()
  rec.perm.mockReset()
  window.localStorage.clear()
  useUiLocaleStore.setState({ choice: null })
})

async function open(kind: string, locale: UiLocale = 'ru') {
  fakeMasters(clientMock)
  const base = clientMock.post.getMockImplementation()!
  clientMock.post.mockImplementation(async (path: string, body: unknown) => (path.includes('/voice/') ? voiceAnswer(path, body) : base(path, body)))
  clientMock.get.mockResolvedValue({ rows: [], next_cursor: null })
  rec.perm.mockResolvedValue('prompt')
  useUiLocaleStore.setState({ choice: locale })
  renderStock(`${LIST}/new?kind=${kind}`, withPost)
  await screen.findByTestId('document-form')
}
const typeAndSend = (v: string) => {
  fireEvent.change(screen.getByTestId('voice-typed'), { target: { value: v } })
  fireEvent.click(screen.getByTestId('voice-typed-send'))
}
let voiceAnswer: (path: string, body: unknown) => unknown = () => ({})
const answer = (over: object = {}) => ({ kind: 'receipt', items: [{ id: 'i1', code: 'B8', name: 'Bolt M8', base_unit: 'pcs' }], quantity: '5', transcript: 'bolt five', ...over })
const recording = (blob = new Blob(['x'], { type: 'audio/webm' })) => ({ stop: vi.fn().mockResolvedValue(blob), cancel: vi.fn() })

describe('voice panel', () => {
  it('is not shown on other kinds', async () => {
    await open('write_off')
    expect(screen.queryByTestId('voice-panel')).not.toBeInTheDocument()
  })

  it.each(['receipt', 'issue', 'transfer'])('is shown on %s, in Russian first, without the PWA hint', async (kind) => {
    await open(kind)
    expect(screen.getByTestId('voice-panel')).toBeInTheDocument()
    expect(screen.getByTestId('voice-status')).toHaveTextContent('Готово')
    expect(screen.queryByTestId('voice-input-hint')).not.toBeInTheDocument()
  })
  it('marks the Kazakh texts as a machine draft', async () => {
    await open('receipt', 'kk')
    expect(screen.getByTestId('voice-kk-draft')).toBeInTheDocument()
  })
  it('remembers the language and survives a failing storage', async () => {
    await open('receipt')
    fireEvent.click(screen.getByTestId('voice-lang-kk'))
    expect(window.localStorage.getItem('letflow.voice_lang')).toBe('kk')
    vi.spyOn(Storage.prototype, 'setItem').mockImplementation(() => { throw new Error('full') })
    fireEvent.click(screen.getByTestId('voice-lang-ru'))
    expect(screen.getByTestId('voice-lang-ru')).toHaveAttribute('aria-pressed', 'true')
    vi.restoreAllMocks()
  })
  it('records after a tap, sends the audio with the language, fills the form and shows what was heard', async () => {
    const r = recording()
    rec.start.mockResolvedValue(r)
    let sent: FormData | null = null
    voiceAnswer = (_p, body) => { sent = body as FormData; return answer() }
    await open('receipt')
    expect(rec.start).not.toHaveBeenCalled()
    fireEvent.click(screen.getByTestId('voice-speak'))
    await screen.findByTestId('voice-stop')
    expect(screen.getByTestId('voice-status')).toHaveTextContent('Слушаю')
    fireEvent.click(screen.getByTestId('voice-stop'))
    await waitFor(() => expect(screen.getByTestId('voice-status')).toHaveTextContent('Понято'))
    expect(sent!.get('lang')).toBe('ru')
    expect((sent!.get('audio') as File).name).toBe('voice.webm')
    expect(screen.getByTestId('voice-heard')).toHaveTextContent('bolt five')
    expect(clientMock.post.mock.calls.some(([p]) => String(p).endsWith('/voice/draft'))).toBe(true)
  })
  it('starts the recorder once on a double tap', async () => {
    rec.start.mockReturnValue(new Promise(() => {}))
    await open('receipt')
    const speak = screen.getByTestId('voice-speak')
    fireEvent.click(speak)
    fireEvent.click(speak)
    expect(rec.start).toHaveBeenCalledTimes(1)
    expect(screen.getByTestId('voice-status')).toHaveTextContent('Ждём микрофон')
  })
  it('cancel stops the recording and sends nothing', async () => {
    const r = recording()
    rec.start.mockResolvedValue(r)
    await open('receipt')
    fireEvent.click(screen.getByTestId('voice-speak'))
    fireEvent.click(await screen.findByTestId('voice-cancel'))
    expect(r.cancel).toHaveBeenCalled()
    expect(screen.getByTestId('voice-status')).toHaveTextContent('Готово')
    expect(clientMock.post.mock.calls.some(([p]) => String(p).includes('/voice/'))).toBe(false)
  })
  it('shows the fix text when the microphone is denied, and nothing is sent', async () => {
    rec.start.mockRejectedValue(new MicError('denied'))
    await open('receipt')
    fireEvent.click(screen.getByTestId('voice-speak'))
    await screen.findByTestId('voice-fix')
    expect(screen.getByTestId('voice-status')).toHaveTextContent('Микрофон не разрешён')
  })
  it('a dismissed question is not a refusal; an insecure page gets its own text', async () => {
    rec.start.mockRejectedValueOnce(new MicError('dismissed')).mockRejectedValueOnce(new MicError('insecure'))
    await open('receipt')
    fireEvent.click(screen.getByTestId('voice-speak'))
    await waitFor(() => expect(screen.getByTestId('voice-status')).toHaveTextContent('Готово'))
    expect(screen.queryByTestId('voice-fix')).not.toBeInTheDocument()
    fireEvent.click(screen.getByTestId('voice-speak'))
    expect(await screen.findByTestId('voice-message')).toHaveTextContent('https')
  })
  it('a typed phrase goes to draft-text; a refusal 503 says voice is off', async () => {
    voiceAnswer = () => { throw { status: 503, code: 'speech_off', message: 'off' } }
    await open('receipt')
    typeAndSend('болт пять')
    expect(await screen.findByTestId('voice-message')).toHaveTextContent('отключён')
    const call = clientMock.post.mock.calls.find(([p]) => String(p).endsWith('/voice/draft-text'))!
    expect(call[1]).toEqual({ text: 'болт пять', lang: 'ru' })
  })
  it('another kind heard changes nothing and says so', async () => {
    voiceAnswer = () => answer({ kind: 'issue' })
    await open('receipt')
    typeAndSend('x')
    expect(await screen.findByTestId('voice-outcome')).toHaveTextContent('Ничего не изменено')
  })

  it.each([
    ['llm_off', { kind: 'unknown', items: [], notice: 'llm_off' }],
    ['kind unknown', { kind: 'unknown', items: [] }],
    ['kind count', { kind: 'count', items: [] }],
  ])('%s: never shows a raw message id and changes nothing', async (_n, body) => {
    voiceAnswer = () => ({ transcript: 'x', ...body })
    await open('receipt')
    typeAndSend('x')
    await waitFor(() => expect(screen.getByTestId('voice-heard')).toHaveTextContent('x'))
    expect(screen.getByTestId('voice-panel').textContent).not.toContain('stock.doc.kind.')
    expect(screen.queryByText(/другой вид документа/)).not.toBeInTheDocument()
    if ('notice' in body) { // llm_off: only the model-off text, no outcome line
      expect(screen.getByTestId('voice-message')).toHaveTextContent('не разобрана')
      expect(screen.queryByTestId('voice-outcome')).not.toBeInTheDocument()
    }
  })
  it('the request carries an abort signal that Cancel fires', async () => {
    voiceAnswer = () => new Promise(() => {})
    await open('receipt')
    typeAndSend('x')
    const call = await waitFor(() => { const c = clientMock.post.mock.calls.find(([p]) => String(p).endsWith('/voice/draft-text')); expect(c).toBeTruthy(); return c! })
    const signal = call[2] as AbortSignal
    expect(signal.aborted).toBe(false)
    fireEvent.click(await screen.findByTestId('voice-cancel'))
    expect(signal.aborted).toBe(true)
  })
  it.each([
    [413, undefined, 'слишком длинная'],
    [415, undefined, 'формат, который сервер не принимает'],
    [502, undefined, 'Сервис распознавания не ответил'],
    [504, undefined, 'Сервис распознавания не ответил'],
    [403, undefined, 'недоступен'],
    [404, undefined, 'недоступен'],
    [422, 'bad', 'Голосовой ввод не удался'],
  ])('refusal %s is shown in Russian and the form is unchanged', async (status, code, words) => {
    voiceAnswer = () => { throw { status, code, message: 'x' } }
    await open('receipt')
    typeAndSend('x')
    expect(await screen.findByTestId('voice-message')).toHaveTextContent(words)
    expect(screen.queryByTestId('voice-outcome')).not.toBeInTheDocument()
    expect(screen.queryByText(/Bolt M8/)).not.toBeInTheDocument()
  })
  it('a late answer after Cancel is dropped', async () => {
    let late!: (v: unknown) => void
    voiceAnswer = () => new Promise((res) => { late = res })
    await open('receipt')
    typeAndSend('x')
    fireEvent.click(await screen.findByTestId('voice-cancel'))
    late(answer())
    await new Promise((res) => setTimeout(res, 20))
    expect(screen.queryByTestId('voice-outcome')).not.toBeInTheDocument()
    expect(screen.getByTestId('voice-heard')).not.toHaveTextContent('bolt five')
    expect(screen.queryByText(/Bolt M8/)).not.toBeInTheDocument()
    expect(screen.getByTestId('voice-status')).toHaveTextContent('Готово')
  })
  it('a late answer after a kind change is dropped', async () => {
    let late!: (v: unknown) => void
    voiceAnswer = () => new Promise((res) => { late = res })
    await open('receipt')
    typeAndSend('x')
    await waitFor(() => expect(late).toBeDefined())
    fireEvent.change(screen.getAllByRole('combobox', { name: 'Вид' }).find((s) => (s as HTMLSelectElement).value === 'receipt')!, { target: { value: 'issue' } })
    late(answer())
    await new Promise((res) => setTimeout(res, 20))
    expect(screen.queryByTestId('voice-outcome')).not.toBeInTheDocument()
    expect(screen.queryByText(/Bolt M8/)).not.toBeInTheDocument()
  })
  it('a late answer after the form is closed changes nothing and raises nothing', async () => {
    let late!: (v: unknown) => void
    voiceAnswer = () => new Promise((res) => { late = res })
    await open('receipt')
    typeAndSend('x')
    await waitFor(() => expect(late).toBeDefined())
    const errors = vi.spyOn(console, 'error').mockImplementation(() => {})
    cleanup()
    late(answer())
    await new Promise((res) => setTimeout(res, 20))
    expect(screen.queryByTestId('voice-panel')).not.toBeInTheDocument()
    expect(errors).not.toHaveBeenCalled()
    errors.mockRestore()
  })
  it('is not reachable without StockPost', async () => {
    fakeMasters(clientMock)
    clientMock.get.mockResolvedValue({ rows: [], next_cursor: null })
    rec.perm.mockResolvedValue('prompt')
    renderStock(`${LIST}/new?kind=receipt`, withAtom)
    await waitFor(() => expect(screen.queryByTestId('document-form')).not.toBeInTheDocument())
    expect(screen.queryByTestId('voice-panel')).not.toBeInTheDocument()
  })
  it('Cancel during a pending stop sends nothing', async () => {
    let release!: (b: Blob) => void
    const r = { stop: vi.fn(() => new Promise<Blob>((res) => { release = res })), cancel: vi.fn() }
    rec.start.mockResolvedValue(r)
    await open('receipt')
    fireEvent.click(screen.getByTestId('voice-speak'))
    fireEvent.click(await screen.findByTestId('voice-stop'))
    fireEvent.click(await screen.findByTestId('voice-cancel'))
    release(new Blob(['x']))
    await new Promise((res) => setTimeout(res, 20))
    expect(clientMock.post.mock.calls.some(([p]) => String(p).includes('/voice/'))).toBe(false)
    expect(screen.getByTestId('voice-status')).toHaveTextContent('Готово')
  })
  it('while listening the typed phrase and the language are locked', async () => {
    rec.start.mockResolvedValue(recording())
    await open('receipt')
    fireEvent.change(screen.getByTestId('voice-typed'), { target: { value: 'x' } })
    fireEvent.click(screen.getByTestId('voice-speak'))
    await screen.findByTestId('voice-stop')
    expect(screen.getByTestId('voice-typed-send')).toBeDisabled()
    expect(screen.getByTestId('voice-lang-kk')).toBeDisabled()
  })
  it('the example follows the form kind and the phrase language', async () => {
    await open('issue')
    expect(screen.getByTestId('voice-hint')).toHaveTextContent('расход шайба')
    fireEvent.click(screen.getByTestId('voice-lang-kk'))
    expect(screen.getByTestId('voice-hint')).toHaveTextContent('шығыс шайба')
    expect(screen.getByTestId('voice-kk-draft')).toBeInTheDocument()
  })
  it('an item and a place outside the picker lists are named by code, to choose by hand', async () => {
    voiceAnswer = () => answer({ location: { id: 'l9', code: 'A9', name: 'Shelf' } })
    await open('receipt')
    typeAndSend('x')
    expect(await screen.findByTestId('voice-outcome')).toHaveTextContent('B8')
    expect(screen.getByTestId('voice-place-by-hand')).toHaveTextContent('A9')
  })
  it('picks the fix text per browser', () => {
    expect(fixTextId('Mozilla/5.0 (iPhone; CPU iPhone OS 17) Safari')).toBe('stock.voice.fix.iphone')
    expect(fixTextId('Mozilla/5.0 (Linux; Android 14) Chrome/120')).toBe('stock.voice.fix.android')
    expect(fixTextId('Mozilla/5.0 Firefox/120')).toBe('stock.voice.fix.firefox')
    expect(fixTextId('Mozilla/5.0 (Windows) Chrome/120 Safari/537')).toBe('stock.voice.fix.desktop')
    expect(fixTextId('Mozilla/5.0 (Macintosh) Version/17 Safari/605')).toBe('stock.voice.fix.mac')
    expect(fixTextId('curl')).toBe('stock.voice.fix.other')
  })
})

it('a place outside the picker is not set and is not reported as filled', () => {
  const place = { id: 'L9', code: 'L9', name: 'P' }
  const r = applyVoiceDraft(emptyForm('receipt'), { kind: 'receipt', items: [], location: place }, { baseUomId: () => undefined, hasPlace: () => false })
  expect(r.form.locationId).toBe('')
  expect(r.missingPlaces).toHaveLength(1)
  expect(r.outcome.status).toBe('nothing')
})
