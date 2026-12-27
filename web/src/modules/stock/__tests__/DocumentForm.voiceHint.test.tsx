// @vitest-environment jsdom
/** T-3669: the panel replaces the mobile-app link on every form kind. */
import { afterEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { act, cleanup, fireEvent, render, screen } from '@testing-library/react'
import { IntlProvider } from 'react-intl'
import { MemoryRouter } from 'react-router-dom'
import { VoicePanel, defaultVoiceLang } from '../voice/VoicePanel'
import { voiceRu } from '../voice/voiceStrings'
import { emptyForm, type DocKind } from '../documents/documentsModel'
import { parseVoiceDraft } from '../voice/voice.api'
import { MicError, type MicProblem } from '../voice/recorder'
import { useUiLocaleStore, type UiLocale } from '@/i18n/uiLocaleStore'
import { LIST, fakeMasters, renderStock, withPost, withAtom } from './stockTestKit'

expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid-stock' }, isAuthenticated: true }),
}))
const clientMock = vi.hoisted(() => ({ post: vi.fn(), patch: vi.fn(), get: vi.fn(), put: vi.fn(), delete: vi.fn(), postWithHeaders: vi.fn() }))
const fake = vi.hoisted(() => ({ start: vi.fn(), permission: vi.fn() }))
vi.mock('../voice/recorder', async (original) => ({ ...await original<object>(), startRecording: fake.start, queryMicPermission: fake.permission }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))

afterEach(() => {
  cleanup(); vi.restoreAllMocks(); vi.useRealTimers(); vi.resetAllMocks(); localStorage.clear()
  vi.unstubAllEnvs()
  useUiLocaleStore.setState({ choice: null })
})

async function openNewForm(kind: string, locale: UiLocale = 'en') {
  fake.permission.mockResolvedValue('prompt')
  fakeMasters(clientMock)
  clientMock.get.mockResolvedValue({ rows: [], next_cursor: null })
  useUiLocaleStore.setState({ choice: locale })
  renderStock(`${LIST}/new?kind=${kind}`, withPost)
  await screen.findByTestId('document-form')
}

describe('voice panel replaces the PWA hint', () => {
  it('does not offer recording without StockPost', async () => {
    fakeMasters(clientMock); renderStock(`${LIST}/new?kind=receipt`, withAtom)
    expect(screen.queryByTestId('voice-panel')).not.toBeInTheDocument()
  })
  it.each(['receipt', 'issue', 'transfer', 'write_off', 'hand_over', 'return', 'opening'])('%s has no PWA hint; only supported kinds have the panel inside DocBar', async (kind) => {
    await openNewForm(kind)
    expect(screen.queryByTestId('voice-input-hint')).not.toBeInTheDocument()
    const panel = screen.queryByTestId('voice-panel')
    if (['receipt', 'issue', 'transfer'].includes(kind)) {
      expect(panel?.closest('.lf-doc__top')).toBeInTheDocument()
      expect(panel?.closest('.lf-doc__top')?.nextElementSibling).toHaveClass('lf-doc__header')
    } else expect(panel).not.toBeInTheDocument()
  })
})

const answer = { kind: 'receipt', items: [], quantity: null, transcript: 'приход' }
const audio = new Blob(['voice'], { type: 'audio/mp4' })
const defer = <T,>() => { let resolve!: (v: T) => void; let reject!: (e: unknown) => void; const promise = new Promise<T>((yes, no) => { resolve = yes; reject = no }); return { promise, resolve, reject } }
const view = (kind = 'receipt') => <MemoryRouter><IntlProvider locale="ru" messages={voiceRu}><VoicePanel kind={kind} form={emptyForm(kind as DocKind)} onForm={() => {}} catalog={{ baseUomId: () => undefined }} /></IntlProvider></MemoryRouter>
const click = (id: string) => fireEvent.click(screen.getByTestId(`voice-${id}`))
const status = () => screen.getByTestId('voice-status')
it('the real client forwards the abort signal for audio POST', async () => {
  const actual = await vi.importActual<typeof import('@/api/client')>('@/api/client')
  const send = vi.spyOn(window, 'fetch').mockResolvedValue(new Response('{}', { headers: { 'Content-Type': 'application/json' } }))
  const ctl = new AbortController(); await actual.client.post('/api/v1/modules/stock/voice/draft', new FormData(), ctl.signal)
  expect(send.mock.calls[0]![1]?.signal).toBe(ctl.signal); ctl.abort(); expect(send.mock.calls[0]![1]?.signal?.aborted).toBe(true)
})
async function listening() { click('speak'); click('speak'); await act(async () => {}); expect(status()).toHaveTextContent('Слушаю') }
function setup() {
  const r = { stop: vi.fn().mockResolvedValue(audio), cancel: vi.fn() }
  fake.start.mockResolvedValue(r); fake.permission.mockResolvedValue('prompt'); clientMock.post.mockResolvedValue(answer)
  return r
}
it.each(['denied', 'dismissed', 'insecure', 'unsupported', 'unavailable'] as MicProblem[])('microphone %s has recovery text without a request', async (problem) => {
  setup(); fake.start.mockRejectedValue(new MicError(problem)); render(view()); click('speak'); await act(async () => {})
  expect(status()).toHaveTextContent(voiceRu[`stock.voice.${problem === 'denied' ? 'fix.other' : problem === 'dismissed' ? 'status.ready' : `mic.${problem}`}`]!)
  expect(clientMock.post).not.toHaveBeenCalled(); expect(screen.getByTestId('voice-speak')).toBeEnabled()
})
it('starts only after a tap, locks language through Stop, sends multipart and never saves', async () => {
  setup(); render(view()); expect(fake.start).not.toHaveBeenCalled()
  click('options'); click('lang-kk'); await listening()
  expect(fake.start).toHaveBeenCalledTimes(1)
  expect(screen.getByTestId('voice-lang-ru')).toBeDisabled()
  click('stop'); await act(async () => {})
  const [path, body, signal] = clientMock.post.mock.calls[0]!
  expect(path).toBe('/api/v1/modules/stock/voice/draft'); expect(body.get('lang')).toBe('kk')
  expect(body.get('audio').name).toBe('voice.m4a'); expect(signal).toBeInstanceOf(AbortSignal)
  expect(clientMock.post).toHaveBeenCalledTimes(1); expect(status()).toHaveTextContent('Ничего не понято')
})
it.each([[413, 'слишком длинная'], [415, 'формат'], [502, 'не ответил'], [504, 'не ответил'], [403, 'недоступен'], [404, 'недоступен'], [422, 'не удался'], [503, 'отключён']])('refusal %s has Russian recovery text and writes nothing', async (code, text) => {
  setup(); clientMock.post.mockRejectedValue({ status: code }); render(view()); await listening(); click('stop'); await act(async () => {})
  expect(status()).toHaveTextContent(String(text)); expect(clientMock.post).toHaveBeenCalledTimes(1)
  expect(screen.getByTestId('voice-speak')).toBeEnabled()
})
it.each(['cancel', 'kind', 'close'])('drops responses and rejections after %s', async (action) => {
  for (const reject of [false, true]) {
    setup(); const pending = defer<unknown>(); clientMock.post.mockReturnValue(pending.promise)
    const host = render(view()); await listening(); click('stop'); await act(async () => {})
    const signal = clientMock.post.mock.calls.at(-1)![2] as AbortSignal
    if (action === 'cancel') click('cancel'); else if (action === 'kind') host.rerender(view('issue')); else host.unmount()
    expect(signal.aborted).toBe(true)
    await act(async () => { if (reject) pending.reject({ status: 503 }); else pending.resolve(answer) })
    if (action !== 'close') expect(status()).toHaveTextContent('Готово')
    host.unmount(); clientMock.post.mockClear()
  }
})
it.each(['cancel', 'kind', 'close'])('never uploads after %s during recorder stop (resolve or reject)', async (action) => {
  for (const reject of [false, true]) {
    const r = setup(); const pending = defer<Blob>(); r.stop.mockReturnValue(pending.promise)
    const host = render(view()); await listening(); click('stop')
    if (action === 'cancel') click('cancel'); else if (action === 'kind') host.rerender(view('issue')); else host.unmount()
    await act(async () => { if (reject) pending.reject(new Error('stop failed')); else pending.resolve(audio) })
    expect(clientMock.post).not.toHaveBeenCalled()
    if (action !== 'close') expect(status()).toHaveTextContent('Готово')
    host.unmount(); clientMock.post.mockClear()
  }
})
it('cancels a late microphone start and a recording on close', async () => {
  const r = setup(); const pending = defer<typeof r>(); fake.start.mockReturnValue(pending.promise)
  const host = render(view()); click('speak'); click('cancel'); await act(async () => pending.resolve(r))
  expect(r.cancel).toHaveBeenCalledTimes(1); expect(clientMock.post).not.toHaveBeenCalled()
  fake.start.mockResolvedValue(r); await listening(); host.unmount(); expect(r.cancel).toHaveBeenCalledTimes(2)
})
it('auto Stop uses the chosen language, sends once, exposes slow state and times out safely', async () => {
  setup(); clientMock.post.mockReturnValue(new Promise(() => {})); vi.useFakeTimers(); render(view()); await listening()
  await act(async () => { vi.advanceTimersByTime(60_000) }); expect(clientMock.post).toHaveBeenCalledTimes(1)
  fireEvent.click(screen.getByTestId('voice-options')); expect(screen.getByTestId('voice-lang-kk')).toBeDisabled()
  await act(async () => { vi.advanceTimersByTime(10_000) }); expect(status()).toHaveTextContent('ещё')
  await act(async () => { vi.advanceTimersByTime(120_000) }); expect(status()).toHaveTextContent('не ответил')
  expect(clientMock.post.mock.calls[0]![2].aborted).toBe(true)
})
it('model off warns without applying anything', async () => {
  setup(); clientMock.post.mockResolvedValue({ ...answer, notice: 'llm_off' }); render(view()); await listening(); click('stop'); await act(async () => {}); expect(status()).toHaveTextContent('не разобрана')
})
it('remembers the language, tolerates unavailable storage and rejects malformed drafts', () => {
  localStorage.setItem('letflow.voice_lang', 'kk'); expect(defaultVoiceLang('ru')).toBe('kk')
  vi.spyOn(Storage.prototype, 'getItem').mockImplementation(() => { throw new Error('blocked') })
  expect(defaultVoiceLang('ru')).toBe('ru')
  for (const body of [null, {}, { ...answer, items: [null] }, { ...answer, quantity: 1 }]) expect(() => parseVoiceDraft(body)).toThrow()
})
