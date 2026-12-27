// @vitest-environment jsdom
/** REQ-947 part 1 (GUI audit F18): the voice panel starts collapsed to the status line, one Speak button and Options. */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { act, cleanup, fireEvent, render, screen } from '@testing-library/react'
import { IntlProvider } from 'react-intl'
import { MemoryRouter } from 'react-router-dom'
import { VoicePanel } from '../voice/VoicePanel'
import { voiceEn, voiceKk, voiceRu } from '../voice/voiceStrings'
import { emptyForm } from '../documents/documentsModel'
import { MicError } from '../voice/recorder'
import { useUiLocaleStore } from '@/i18n/uiLocaleStore'
import { LIST, fakeMasters, renderStock, withPost } from './stockTestKit'

expect.extend(jestDomMatchers)
vi.mock('@/auth/AuthContext', () => ({ useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid-stock' }, isAuthenticated: true }) }))
const clientMock = vi.hoisted(() => ({ post: vi.fn(), patch: vi.fn(), get: vi.fn(), put: vi.fn(), delete: vi.fn(), postWithHeaders: vi.fn() }))
const rec = vi.hoisted(() => ({ perm: vi.fn(), start: vi.fn() }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))
vi.mock('../voice/recorder', async (importOriginal) => ({ ...(await importOriginal<object>()), queryMicPermission: rec.perm, startRecording: rec.start }))

const draft = (command: string) => ({ kind: 'unknown', items: [], location: null, to_location: null, quantity: null, transcript: 'фраза', command })
const MSGS = { en: voiceEn, ru: voiceRu, kk: voiceKk }
const ids = (...names: string[]) => names.map((n) => `voice-${n}`)
const q = (id: string) => screen.queryByTestId(id)
const g = (id: string) => screen.getByTestId(id)
const open = () => fireEvent.click(g('voice-options'))
function view(opts: { locale?: 'en' | 'ru' | 'kk'; kind?: string; saveFirst?: boolean } = {}) {
  const { locale = 'ru', kind = 'receipt', saveFirst = true } = opts
  const el = (k: string) => <MemoryRouter><IntlProvider locale={locale} messages={MSGS[locale]}>
    <VoicePanel kind={k} form={emptyForm('receipt')} onForm={() => {}} catalog={{ baseUomId: () => undefined }}
      onSave={async () => 'saved'} saveFirst={saveFirst ? async () => 'd1' : undefined} /></IntlProvider></MemoryRouter>
  const r = render(el(kind))
  return { ...r, again: (k: string) => r.rerender(el(k)) }
}
const say = async (text = 'фраза') => {
  if (!q('voice-typed')) open()
  fireEvent.change(g('voice-typed'), { target: { value: text } })
  fireEvent.click(g('voice-typed-send')); await act(async () => {})
}
const OPTION_IDS = [...ids('lang-ru', 'lang-kk', 'mode-toggle', 'mode-hold', 'pause-1500', 'window-6000', 'train-post', 'typed', 'typed-send', 'hint')]

beforeEach(() => { rec.perm.mockResolvedValue('prompt'); useUiLocaleStore.getState().setLocaleTransient('ru') })
afterEach(() => { cleanup(); vi.resetAllMocks(); localStorage.clear(); useUiLocaleStore.getState().reloadFromEnvironment() })

describe('the collapsed voice panel', () => {
  it('AC1 collapsed: only voice-status, voice-speak, voice-options; none of voice-lang-*, voice-mode-*, voice-pause-*, voice-window-*, voice-train-post, voice-typed, voice-typed-send, voice-heard, voice-hint', async () => {
    view(); await act(async () => {})
    for (const id of ids('status', 'speak', 'options')) expect(g(id)).toBeInTheDocument()
    for (const id of [...OPTION_IDS, 'voice-heard']) expect(q(id)).not.toBeInTheDocument()
    expect(g('voice-panel').querySelectorAll('button')).toHaveLength(2)
  })

  it('AC1 the machine-draft note is not a fourth element of the collapsed panel (en, kk) and sits in the options', async () => {
    for (const locale of ['en', 'kk'] as const) {
      const { unmount } = view({ locale }); await act(async () => {})
      expect(q('voice-kk-draft')).not.toBeInTheDocument()
      open(); expect(g('voice-kk-draft')).toBeInTheDocument(); unmount()
    }
  })

  it('AC1 voice-speak is not a primary button; the only primary button of the form is Save', async () => {
    fakeMasters(clientMock); clientMock.get.mockResolvedValue({ rows: [], next_cursor: null })
    renderStock(`${LIST}/new?kind=receipt`, withPost)
    await screen.findByTestId('voice-panel')
    expect(g('voice-speak')).not.toHaveClass('lf-btn--primary')
    expect(g('voice-panel').querySelector('.lf-btn--primary')).toBeNull()
    const primaries = [...document.querySelectorAll('.lf-btn--primary')]
    expect(primaries.length).toBeGreaterThan(0)
    expect(primaries.every((b) => !g('voice-panel').contains(b))).toBe(true)
  })

  it.each([['en', 'Speak', 'Hold to speak', 'Try again'], ['ru', voiceRu['stock.voice.speak'], voiceRu['stock.voice.holdToSpeak'], voiceRu['stock.voice.tryAgain']], ['kk', voiceKk['stock.voice.speak'], voiceKk['stock.voice.holdToSpeak'], voiceKk['stock.voice.tryAgain']]] as const)('AC1 the word of the button (%s): speak, hold, try again when blocked', async (locale, speak, holdText, tryAgain) => {
    expect(speak).toBe(MSGS[locale]['stock.voice.speak']); expect(tryAgain).toBe(MSGS[locale]['stock.voice.tryAgain'])
    const first = view({ locale }); await act(async () => {})
    expect(g('voice-speak')).toHaveTextContent(speak!)
    first.unmount(); localStorage.setItem('letflow.voice_mode', 'hold')
    const second = view({ locale }); await act(async () => {})
    expect(g('voice-speak')).toHaveTextContent(MSGS[locale]['stock.voice.holdToSpeak']!); expect(holdText).toBe(MSGS[locale]['stock.voice.holdToSpeak'])
    second.unmount(); localStorage.clear(); rec.perm.mockResolvedValue('denied')
    view({ locale }); await act(async () => {})
    expect(g('voice-speak')).toHaveTextContent(tryAgain!)
  })

  it('AC2 the panel is a child of the block lf-doc__top, after the bar, and not inside the bar', async () => {
    fakeMasters(clientMock); clientMock.get.mockResolvedValue({ rows: [], next_cursor: null })
    renderStock(`${LIST}/new?kind=receipt`, withPost)
    const panel = await screen.findByTestId('voice-panel')
    const top = panel.closest('.lf-doc__top')!
    expect(panel.parentElement).toBe(top)
    expect(top.firstElementChild).not.toBe(panel)
    expect(panel.previousElementSibling).not.toBeNull()
  })

  it('AC3 Options opens and closes the block; aria-expanded and aria-controls point at it; the controls are disabled while busy; the options are closed again after the form is left (kind change)', async () => {
    const ctl = { stop: vi.fn(), cancel: vi.fn() }
    rec.start.mockResolvedValue(ctl)
    const v = view(); await act(async () => {})
    expect(g('voice-options')).toHaveAttribute('aria-expanded', 'false')
    open()
    expect(g('voice-options')).toHaveAttribute('aria-expanded', 'true')
    const block = document.getElementById(g('voice-options').getAttribute('aria-controls')!)!
    expect(block).toContainElement(g('voice-typed')); expect(block).toContainElement(g('voice-lang-ru'))
    open(); expect(q('voice-typed')).not.toBeInTheDocument(); expect(document.getElementById(block.id)).toBeNull()
    open()
    fireEvent.click(g('voice-speak')); await act(async () => {})
    for (const id of ids('lang-ru', 'lang-kk', 'mode-toggle', 'mode-hold', 'pause-1500', 'window-6000', 'train-post')) expect(g(id)).toBeDisabled()
    fireEvent.click(g('voice-cancel'))
    v.again('issue'); await act(async () => {})
    expect(g('voice-options')).toHaveAttribute('aria-expanded', 'false'); expect(q('voice-typed')).not.toBeInTheDocument()
  })

  it('AC4 both groups of seconds show a visible text (en, ru, kk) and keep the values', async () => {
    for (const locale of ['en', 'ru', 'kk'] as const) {
      const v = view({ locale }); await act(async () => {}); open()
      for (const key of ['stock.voice.pause', 'stock.voice.post.window']) {
        const text = MSGS[locale][key]!
        const label = screen.getAllByText(text).find((n) => n.classList.contains('lf-label'))
        expect(label, `${locale} ${key}`).toBeDefined()
        expect(screen.getByRole('group', { name: text })).toBeInTheDocument()
      }
      expect(g('voice-pause-1500')).toHaveTextContent(`1.5 ${MSGS[locale]['stock.voice.sec']}`)
      expect(g('voice-window-6000')).toBeInTheDocument()
      v.unmount()
    }
  })

  it('AC4 without the posting dialogue (no saveFirst) the confirmation group and the training stay away', async () => {
    view({ saveFirst: false }); await act(async () => {}); open()
    expect(q('voice-window-6000')).not.toBeInTheDocument(); expect(q('voice-train-post')).not.toBeInTheDocument()
    expect(g('voice-pause-1500')).toBeInTheDocument()
  })

  it('AC5 after a phrase the heard line and the outcome line are visible with the options closed; blocked: the fix text of the browser is in the status line', async () => {
    clientMock.post.mockResolvedValue({ ...draft('none'), kind: 'issue' })
    view(); await act(async () => {}); await say(); open()
    expect(g('voice-heard')).toHaveTextContent('фраза'); expect(q('voice-typed')).not.toBeInTheDocument()
    cleanup(); vi.resetAllMocks(); rec.perm.mockResolvedValue('denied')
    view(); await act(async () => {})
    expect(g('voice-status')).toHaveTextContent(voiceRu['stock.voice.status.blocked']!)
    expect(g('voice-status').textContent!.length).toBeGreaterThan(voiceRu['stock.voice.status.blocked']!.length + 3)
    expect(q('voice-typed')).not.toBeInTheDocument()
  })

  describe('AC6 the controls per state', () => {
    it('ready: collapsed; options open: the whole block', async () => {
      view(); await act(async () => {})
      expect(g('voice-speak')).toBeEnabled(); expect(g('voice-options')).toBeEnabled(); expect(q('voice-cancel')).not.toBeInTheDocument()
      open(); for (const id of OPTION_IDS) expect(g(id)).toBeInTheDocument()
      expect(g('voice-heard')).toHaveTextContent(voiceRu['stock.voice.heard.none']!)
    })
    it('waiting: the status, Cancel; Speak is off', async () => {
      rec.start.mockReturnValue(new Promise(() => {})); view(); await act(async () => {})
      fireEvent.click(g('voice-speak')); await act(async () => {})
      expect(g('voice-status')).toHaveTextContent(voiceRu['stock.voice.status.waiting']!)
      expect(g('voice-speak')).toBeDisabled(); expect(g('voice-cancel')).toBeInTheDocument(); expect(g('voice-options')).toBeEnabled()
    })
    it('listening: the level bar and Stop stay visible with the options closed', async () => {
      rec.start.mockResolvedValue({ stop: vi.fn(), cancel: vi.fn() }); view(); await act(async () => {})
      fireEvent.click(g('voice-speak')); await act(async () => {})
      expect(g('voice-status')).toHaveTextContent(voiceRu['stock.voice.status.listening']!)
      expect(g('voice-level')).toBeInTheDocument(); expect(g('voice-stop')).toBeInTheDocument(); expect(g('voice-cancel')).toBeInTheDocument()
    })
    it('sending: the status and Cancel', async () => {
      clientMock.post.mockReturnValue(new Promise(() => {})); view(); await act(async () => {}); await say()
      expect(g('voice-status')).toHaveTextContent(voiceRu['stock.voice.status.sending']!); expect(g('voice-cancel')).toBeInTheDocument()
      expect(g('voice-typed-send')).toBeDisabled()
    })
    it('understood: a filled form shows the heard line and the outcome line', async () => {
      clientMock.post.mockResolvedValue({ kind: 'receipt', items: [{ id: 'i1', code: 'B8', name: 'Bolt', base_unit: 'pcs' }], quantity: '5', transcript: 'фраза' })
      view(); await act(async () => {}); await say()
      expect(g('voice-status')).toHaveTextContent(voiceRu['stock.voice.status.understood']!)
      expect(g('voice-heard')).toHaveTextContent('фраза'); expect(g('voice-outcome')).toBeInTheDocument()
    })
    it('nothing understood: an unknown phrase shows the outcome line with the reason', async () => {
      clientMock.post.mockResolvedValue(draft('none')); view(); await act(async () => {}); await say()
      expect(g('voice-status')).toHaveTextContent(voiceRu['stock.voice.status.nothing']!)
      expect(g('voice-outcome').textContent!.trim().length).toBeGreaterThan(0); expect(g('voice-heard')).toHaveTextContent('фраза')
    })
    it('the post command without a recording names its reason in the status line', async () => {
      clientMock.post.mockResolvedValue(draft('post')); view(); await act(async () => {}); await say()
      expect(g('voice-status')).toHaveTextContent(voiceRu['stock.voice.post.needsVoice']!); expect(g('voice-heard')).toHaveTextContent('фраза')
    })
    it('the save command says so in the status line', async () => {
      clientMock.post.mockResolvedValue(draft('save')); view(); await act(async () => {}); await say()
      expect(g('voice-status')).toHaveTextContent(voiceRu['stock.voice.save.done']!)
    })
    it('problem: a refused send shows its own reason in the status line', async () => {
      clientMock.post.mockRejectedValue({ status: 502 }); view(); await act(async () => {}); await say()
      expect(g('voice-status')).toHaveTextContent(voiceRu['stock.voice.err.provider']!); expect(g('voice-speak')).toBeEnabled()
    })
    it('microphone not allowed: the start problem is in the status line', async () => {
      rec.start.mockRejectedValue(new MicError('denied')); view(); await act(async () => {})
      fireEvent.click(g('voice-speak')); await act(async () => {})
      expect(g('voice-status')).toHaveTextContent(voiceRu['stock.voice.status.blocked']!); expect(g('voice-speak')).toHaveTextContent(voiceRu['stock.voice.tryAgain']!)
    })
  })

  it('AC8 no new localStorage key: the keys after a full session are the four letflow.voice_* keys of today', async () => {
    view(); await act(async () => {}); open()
    fireEvent.click(g('voice-lang-kk')); fireEvent.click(g('voice-mode-toggle')); fireEvent.click(g('voice-pause-1500')); fireEvent.click(g('voice-window-6000'))
    open()
    const keys = Object.keys(localStorage).sort()
    expect(keys).toEqual(['letflow.voice_lang', 'letflow.voice_mode', 'letflow.voice_pause_ms', 'letflow.voice_post_window_ms'])
  })

  it('AC9 no stock post permission: no panel', async () => {
    fakeMasters(clientMock); clientMock.get.mockResolvedValue({ rows: [], next_cursor: null })
    renderStock(`${LIST}/new?kind=receipt`)
    await screen.findByTestId('page-header')
    expect(q('voice-panel')).not.toBeInTheDocument(); expect(q('voice-options')).not.toBeInTheDocument()
  })
})

describe('the short voice strings (REQ-947 part 3)', () => {
  it('FIXED the three strings are the new ones in ru and kk, kk differs from ru, en is unchanged', () => {
    expect([voiceRu['stock.voice.title'], voiceRu['stock.voice.status.ready'], voiceRu['stock.voice.options']]).toEqual(['Голос', 'Готово: говорите', 'Опции'])
    expect([voiceKk['stock.voice.title'], voiceKk['stock.voice.status.ready'], voiceKk['stock.voice.options']]).toEqual(['Дауыс', 'Дайын: сөйлеңіз', 'Баптау'])
    for (const k of ['stock.voice.title', 'stock.voice.status.ready', 'stock.voice.options'] as const) expect(voiceKk[k]).not.toBe(voiceRu[k])
    expect([voiceEn['stock.voice.title'], voiceEn['stock.voice.status.ready'], voiceEn['stock.voice.options']]).toEqual(['Voice input', 'Ready: press Speak', 'Options'])
  })
})
