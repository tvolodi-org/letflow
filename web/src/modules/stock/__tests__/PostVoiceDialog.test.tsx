// @vitest-environment jsdom
/** T-3584: POST BY VOICE in the web form: the confirmation dialogue, the training and the SAVE command. */
import { afterEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { act, cleanup, fireEvent, render, screen } from '@testing-library/react'
import { IntlProvider } from 'react-intl'
import { PostVoiceDialog } from '../voice/PostVoiceDialog'
import { VoicePanel } from '../voice/VoicePanel'
import { voiceRu } from '../voice/voiceStrings'
import { emptyForm } from '../documents/documentsModel'

expect.extend(jestDomMatchers)
const clientMock = vi.hoisted(() => ({ post: vi.fn() }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))
const rec = vi.hoisted(() => ({ start: vi.fn(), perm: vi.fn() }))
vi.mock('../voice/recorder', async (importOriginal) => ({ ...(await importOriginal<object>()), startRecording: rec.start, queryMicPermission: rec.perm }))

afterEach(() => { cleanup(); vi.useRealTimers(); vi.resetAllMocks(); vi.unstubAllGlobals() })
const audio = new Blob(['x'], { type: 'audio/webm' })
const intent = { token: 'tok-1', spoken: 'Провести документ: приход. Скажите Подтверждаю.' }
const dlg = (p: Partial<React.ComponentProps<typeof PostVoiceDialog>> = {}) => {
  const onClose = vi.fn()
  const saveFirst = vi.fn().mockResolvedValue('doc-1')
  render(<IntlProvider locale="ru" messages={voiceRu}><PostVoiceDialog lang="ru" audio={audio} saveFirst={saveFirst} onClose={onClose} {...p} /></IntlProvider>)
  return { onClose, saveFirst }
}
const settle = () => act(async () => { await new Promise((r) => setTimeout(r, 20)) })
const status = () => screen.getByTestId('post-voice-status')
const stubSpeech = (voices: { lang: string }[]) => {
  const speak = vi.fn((u: { onend?: () => void }) => queueMicrotask(() => u.onend?.()))
  vi.stubGlobal('speechSynthesis', { getVoices: () => voices, speak, cancel: vi.fn() })
  vi.stubGlobal('SpeechSynthesisUtterance', class { onend?: () => void; constructor(public text: string) {} })
  return speak
}

describe('post by voice dialogue (web)', () => {
  it('saves first, shows the server summary, the big Confirm button posts with by=button', async () => {
    rec.start.mockRejectedValue(new Error('no mic'))
    clientMock.post.mockResolvedValueOnce(intent).mockResolvedValueOnce({ outcome: 'posted', reason: null })
    const { saveFirst, onClose } = dlg(); await settle()
    expect(saveFirst).toHaveBeenCalledTimes(1)
    expect(clientMock.post.mock.calls[0]![0]).toContain('/voice/documents/doc-1/post-intent')
    expect(screen.getByTestId('post-voice-summary')).toHaveTextContent(intent.spoken)
    fireEvent.click(screen.getByText('Подтверждаю')); await settle()
    expect(clientMock.post.mock.calls[1]![0]).toContain('/post-confirm')
    expect(clientMock.post.mock.calls[1]![1]).toEqual({ token: 'tok-1', by: 'button' })
    expect(status()).toHaveTextContent('Проведён')
    fireEvent.click(screen.getByText('Закрыть')); expect(onClose).toHaveBeenCalledWith(true)
  })
  it('a four-eyes document: issued but not posted, with the reason', async () => {
    rec.start.mockRejectedValue(new Error('no mic'))
    clientMock.post.mockResolvedValueOnce(intent).mockResolvedValueOnce({ outcome: 'issued_not_posted', reason: 'four_eyes' })
    dlg(); await settle(); fireEvent.click(screen.getByText('Подтверждаю')); await settle()
    expect(status()).toHaveTextContent('Отправлено, не проведён: four_eyes')
  })
  it('a known reason code is shown in words, not as the code', async () => {
    rec.start.mockRejectedValue(new Error('no mic'))
    clientMock.post.mockResolvedValueOnce(intent).mockResolvedValueOnce({ outcome: 'issued_not_posted', reason: 'interrupted' })
    dlg(); await settle(); fireEvent.click(screen.getByText('Подтверждаю')); await settle()
    expect(status()).toHaveTextContent('Отправлено, не проведён: Прервано до проведения')
  })
  it('Cancel sends nothing and the token is dropped', async () => {
    rec.start.mockRejectedValue(new Error('no mic'))
    clientMock.post.mockResolvedValueOnce(intent)
    const { onClose } = dlg(); await settle(); fireEvent.click(screen.getByText('Отмена')); await settle()
    expect(status()).toHaveTextContent('Отменено')
    expect(clientMock.post).toHaveBeenCalledTimes(1)
    fireEvent.click(screen.getByText('Закрыть')); expect(onClose).toHaveBeenCalledWith(false) // a cancel keeps the form open
  })
  it('a refused save ends the dialogue: no question, no server post call', async () => {
    dlg({ saveFirst: vi.fn().mockResolvedValue(null) }); await settle()
    expect(status()).toHaveTextContent('Не сохранено')
    expect(clientMock.post).not.toHaveBeenCalled()
  })
  it('refusals: company switch off (422) and no right (403) show their own text', async () => {
    clientMock.post.mockRejectedValueOnce({ status: 422, code: 'https://x/problems/unprocessable-entity', details: { reason: 'voice_post_off' } }); dlg(); await settle()
    expect(status()).toHaveTextContent('выключено'); cleanup()
    clientMock.post.mockRejectedValueOnce({ status: 403 }); dlg(); await settle()
    expect(status()).toHaveTextContent('Нет права'); cleanup()
    clientMock.post.mockRejectedValueOnce({ status: 422, details: { reason: 'too_many_lines' } }); dlg(); await settle()
    expect(status()).toHaveTextContent('Не удалось провести: Слишком много строк')
  })
  it('a lost answer asks once more with the same token', async () => {
    rec.start.mockRejectedValue(new Error('no mic'))
    clientMock.post.mockResolvedValueOnce(intent).mockRejectedValueOnce({ status: 503 }).mockResolvedValueOnce({ outcome: 'posted', reason: null })
    dlg(); await settle(); fireEvent.click(screen.getByText('Подтверждаю')); await settle()
    expect(clientMock.post).toHaveBeenCalledTimes(3)
    expect(clientMock.post.mock.calls[2]![1]).toEqual({ token: 'tok-1', by: 'button' })
    expect(status()).toHaveTextContent('Проведён')
  })
  it('reads the summary aloud with a Russian voice; without one it says so and keeps the screen text', async () => {
    rec.start.mockRejectedValue(new Error('no mic'))
    const speak = stubSpeech([{ lang: 'ru-RU' }])
    clientMock.post.mockResolvedValueOnce(intent); dlg(); await settle()
    expect(speak).toHaveBeenCalledTimes(1)
    expect(screen.queryByTestId('post-voice-novoice')).toBeNull(); cleanup()
    const kk = stubSpeech([{ lang: 'ru-RU' }])
    clientMock.post.mockResolvedValueOnce(intent); dlg({ lang: 'kk' }); await settle()
    expect(kk).not.toHaveBeenCalled() // never Kazakh with a Russian voice
    expect(screen.getByTestId('post-voice-novoice')).toBeInTheDocument()
  })
  it('the server reason codes of the confirm path are sentences, not codes', async () => {
    rec.start.mockRejectedValue(new Error('no mic'))
    clientMock.post.mockResolvedValueOnce(intent).mockResolvedValueOnce({ outcome: 'cancelled', reason: 'not_confirmed' })
    dlg(); await settle(); fireEvent.click(screen.getByText('Подтверждаю')); await settle()
    expect(status()).toHaveTextContent('Отменено: Не подтверждено')
    const codes = ['cancel_word', 'document_changed', 'confirmation_in_progress', 'field_invalid', 'field_not_allowed']
    for (const c of codes) expect(voiceRu[`stock.voice.post.reason.${c}`]).toBeTruthy()
  })
  it('the say line names the confirmation word of the PHRASE language, not of the UI language', async () => {
    rec.start.mockRejectedValue(new Error('no mic'))
    clientMock.post.mockResolvedValueOnce(intent); dlg({ lang: 'kk' }); await settle()
    expect(screen.getByText(/Растаймын/)).toBeInTheDocument()
  })
  it('the listening window is rearmed on the first speech: a late speaker is not cut off', async () => {
    const stop = vi.fn().mockResolvedValue(audio)
    let level: (db: number) => void = () => {}
    rec.start.mockImplementation(async (_s: unknown, cb: (db: number) => void) => { level = cb; return { stop, cancel: vi.fn() } })
    clientMock.post.mockResolvedValueOnce(intent); dlg({ windowMs: 300 }); await act(async () => { await new Promise((r) => setTimeout(r, 450)) }) // reading ends, the window opens
    act(() => { level(-60); level(-30); level(-30) }) // speech heard inside the 300 ms window
    await act(async () => { await new Promise((r) => setTimeout(r, 500)) })
    expect(stop).not.toHaveBeenCalled() // the first-window timer did not end the phrase mid-word
  })
  it('the silence in the window ends the dialogue: nothing heard, nothing sent, the token is dropped', async () => {
    // REQ-955 AC12 check 2: the recorder answers, the room stays silent: the window (6 s by default) closes itself.
    vi.useFakeTimers()
    const cancel = vi.fn()
    const stop = vi.fn().mockResolvedValue(audio)
    rec.start.mockResolvedValue({ stop, cancel })
    clientMock.post.mockResolvedValueOnce(intent)
    const { onClose } = dlg() // the default window: no speech within it = cancel
    const started = Date.now()
    // the clock is advanced in steps: every step lets the pending promises (the save, the intent, the reading) run
    for (let step = 0; step < 12 && !status().textContent?.includes('Отменено'); step++) {
      await act(async () => { await vi.advanceTimersByTimeAsync(1000) })
    }
    const elapsed = Date.now() - started
    expect(status()).toHaveTextContent('Отменено: ничего не услышал')
    expect(elapsed).toBeGreaterThanOrEqual(5000) // the window is the default 6 s, not 3 s
    expect(elapsed).toBeLessThanOrEqual(9000) // the window is the default 6 s, not 10 s
    expect(stop).not.toHaveBeenCalled() // no phrase was heard: the recorder is closed, no audio is sent
    expect(cancel).toHaveBeenCalled()
    expect(clientMock.post).toHaveBeenCalledTimes(1) // the intent only: the confirm route was never called
    expect(clientMock.post.mock.calls.some((c) => String(c[0]).includes('/post-confirm'))).toBe(false)
    // the token is dropped: the closed dialogue offers only the Close button and it sends nothing
    fireEvent.click(screen.getByText('Закрыть'))
    expect(clientMock.post).toHaveBeenCalledTimes(1)
    expect(onClose).toHaveBeenCalledWith(false) // a silence keeps the form open
  })
  it('training rehearses the whole dialogue and sends nothing', async () => {
    rec.start.mockRejectedValue(new Error('no mic'))
    const { saveFirst } = dlg({ practice: 'Тренировочный документ', audio: null }); await settle()
    expect(screen.getByTestId('post-voice-summary')).toHaveTextContent('Тренировочный документ')
    fireEvent.click(screen.getByText('Подтверждаю')); await settle()
    expect(status()).toHaveTextContent('Тренировка окончена')
    expect(saveFirst).not.toHaveBeenCalled(); expect(clientMock.post).not.toHaveBeenCalled()
  })
})

describe('the voice panel commands', () => {
  const panel = (extra: object = {}) => {
    rec.perm.mockResolvedValue('prompt')
    const onSave = vi.fn().mockResolvedValue('saved')
    render(<IntlProvider locale="ru" messages={voiceRu}><VoicePanel kind="receipt" form={emptyForm('receipt')} onForm={vi.fn()} catalog={{ baseUomId: () => undefined }} onSave={onSave} saveFirst={vi.fn().mockResolvedValue('d1')} {...extra} /></IntlProvider>)
    return { onSave }
  }
  const say = async (text: string) => {
    if (!screen.queryByTestId('voice-typed')) fireEvent.click(screen.getByTestId('voice-options'))
    fireEvent.change(screen.getByTestId('voice-typed'), { target: { value: text } })
    fireEvent.click(screen.getByTestId('voice-typed-send')); await act(async () => {})
  }
  const cmd = (command: string) => ({ kind: 'unknown', items: [], location: null, to_location: null, quantity: null, transcript: command, command })
  it('«сохрани» saves the draft by the Save path, says Сохранено, never opens the posting dialogue', async () => {
    const { onSave } = panel(); clientMock.post.mockResolvedValue(cmd('save')); await say('сохрани')
    expect(onSave).toHaveBeenCalledTimes(1)
    expect(screen.getByTestId('voice-status')).toHaveTextContent('Сохранено')
    expect(screen.queryByTestId('post-voice-dialog')).toBeNull()
  })
  it('a refused save says why', async () => {
    const { onSave } = panel(); onSave.mockResolvedValue('refused'); clientMock.post.mockResolvedValue(cmd('save')); await say('сохрани документ')
    expect(screen.getByTestId('voice-status')).toHaveTextContent('сервер отклонил')
  })
  it('a TYPED post command does not post: the server needs the audio of the command', async () => {
    panel(); clientMock.post.mockResolvedValue(cmd('post')); await say('проведи документ')
    expect(screen.getByTestId('voice-status')).toHaveTextContent('Проведение голосом')
    expect(screen.queryByTestId('post-voice-dialog')).toBeNull()
  })
  it('a SPOKEN post command opens the dialogue with the command audio and the confirmation sends it', async () => {
    const spoken = new Blob(['cmd'], { type: 'audio/webm' })
    rec.start.mockResolvedValueOnce({ stop: vi.fn().mockResolvedValue(spoken), cancel: vi.fn() }).mockRejectedValue(new Error('no mic'))
    panel(); clientMock.post.mockResolvedValueOnce(cmd('post')).mockResolvedValueOnce(intent).mockResolvedValueOnce({ outcome: 'posted', reason: null })
    fireEvent.click(screen.getByTestId('voice-speak')); await settle()
    fireEvent.click(await screen.findByTestId('voice-stop')); await settle(); await settle()
    expect(clientMock.post.mock.calls[1]![0]).toContain('/post-intent')
    expect((clientMock.post.mock.calls[1]![1] as FormData).get('audio')).toBeInstanceOf(Blob)
    fireEvent.click(await screen.findByText('Подтверждаю')); await settle()
    expect(clientMock.post.mock.calls[2]![0]).toContain('/post-confirm')
    expect(screen.getByTestId('post-voice-status')).toHaveTextContent('Проведён')
  })
  it('the training button opens the rehearsal without a server call', async () => {
    panel(); fireEvent.click(screen.getByTestId('voice-options')); fireEvent.click(screen.getByTestId('voice-train-post')); await settle()
    expect(screen.getByTestId('post-voice-dialog')).toBeInTheDocument()
    expect(clientMock.post).not.toHaveBeenCalled()
  })
})
