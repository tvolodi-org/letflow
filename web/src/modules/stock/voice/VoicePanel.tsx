/** T-3669/T-3670: recording, typed phrase, "I heard" and the fill of the form from the draft (never saves). */
import { useCallback, useEffect, useId, useRef, useState } from 'react'
import { useIntl } from 'react-intl'
import { AlertTriangle, Check, Loader2, Mic, MicOff } from 'lucide-react'
import { Button } from '@/components/ui/Button'
import { Field } from '@/components/ui/Field'
import type { FormState } from '../documents/documentsModel'
import { applyVoiceDraft, fillVoiceItem, type VoiceCatalog, type VoiceItem, type VoiceOutcome, type VoicePlace } from './applyVoiceDraft'
import { POST_PRACTICE, VOICE_EXAMPLES, voiceBrowser } from './voiceStrings'
import { MicError, queryMicPermission, startRecording, type Recording } from './recorder'
import { PAUSES_MS, WINDOWS_MS, createPauseDetector, loadVoiceSettings, saveVoiceSetting, type VoiceMode } from './voiceLevel'
import { PostVoiceDialog } from './PostVoiceDialog'
import { postVoiceAudio, postVoiceText, voiceErrorId, type VoiceDraft, type VoiceLang } from './voice.api'
const LANG_KEY = 'letflow.voice_lang'
const ICON = { ready: Mic, waiting: Loader2, listening: Mic, sending: Loader2, understood: Check, nothing: AlertTriangle, problem: AlertTriangle, blocked: MicOff }
type Status = keyof typeof ICON
export function defaultVoiceLang(locale: string): VoiceLang {
  try {
    const saved = localStorage.getItem(LANG_KEY)
    if (saved === 'ru' || saved === 'kk') return saved
  } catch { /* preference storage must not block recording */ }
  return [locale, ...(navigator.languages ?? [])].map((l) => l.slice(0, 2)).find((l): l is VoiceLang => l === 'ru' || l === 'kk') ?? 'ru'
}
/** Kinds with a text in the document catalog; the server may also answer 'unknown' or 'count'. */
const CATALOG_KINDS = ['receipt', 'issue', 'write_off', 'transfer', 'hand_over', 'return', 'opening', 'quick_count', 'inspection']
interface Props {
  kind: string; form: FormState; onForm: (next: FormState) => void; catalog: VoiceCatalog
  /** T-3584: the same path as the Save button (never posts): true = saved. Absent = no save command. */
  onSave?: () => Promise<'saved' | 'invalid' | 'refused'>
  /** T-3584: saves quietly and answers the document id (null = refused); absent = no posting by voice. */
  saveFirst?: () => Promise<string | null>
  /** The posting dialogue ended (the draft was saved first): the form moves on. */
  onPostClosed?: (done: boolean) => void
}
export function VoicePanel({ kind, form, onForm, catalog, onSave, saveFirst, onPostClosed }: Props) {
  const intl = useIntl()
  const t = (id: string) => intl.formatMessage({ id: `stock.voice.${id}` })
  const [lang, setLang] = useState(() => defaultVoiceLang(intl.locale))
  const [status, setStatus] = useState<Status>('ready')
  const [message, setMessage] = useState<string | null>(null)
  const [slow, setSlow] = useState(false)
  const [settings, setSettings] = useState(loadVoiceSettings)
  const [level, setLevel] = useState(0)
  const heldAt = useRef(0)
  const quietSince = useRef(false) // speech was heard in this recording
  const [outcome, setOutcome] = useState<VoiceOutcome | null>(null)
  const [heard, setHeard] = useState('')
  const [post, setPost] = useState<{ audio: Blob | null; practice?: string } | null>(null)
  const lastAudio = useRef<Blob | null>(null)
  const [phrase, setPhrase] = useState('')
  /** REQ-947: the options block is closed whenever the form opens or the kind changes; never stored. */
  const [open, setOpen] = useState(false)
  const optionsId = useId()
  const [missing, setMissing] = useState<VoicePlace[]>([])
  /** T-3630: the lines the phrases added in this panel, as the person heard them. */
  const [lines, setLines] = useState<string[]>([])
  const formRef = useRef(form)
  formRef.current = form
  const heardAdds = useRef(false)
  const seq = useRef(0)
  const rec = useRef<Recording | null>(null)
  const abort = useRef<AbortController | null>(null)
  const active = useRef(false)
  const timers = useRef<number[]>([])
  const clearTimers = useCallback(() => { timers.current.forEach(window.clearTimeout); timers.current = [] }, [])
  const dispose = useCallback(() => {
    seq.current += 1; abort.current?.abort(); rec.current?.cancel(); rec.current = null; active.current = false; clearTimers()
  }, [clearTimers])
  const reset = useCallback(() => { dispose(); setStatus('ready'); setMessage(null); setSlow(false); setOutcome(null); setLevel(0) }, [dispose])
  useEffect(() => {
    reset(); setOpen(false)
    const mine = seq.current
    void queryMicPermission().then((p) => { if (seq.current === mine && p === 'denied') setStatus('blocked') })
    return dispose
  }, [kind, reset, dispose])
  const fail = (id: string, next: Status = 'problem') => { clearTimers(); setLevel(0); active.current = false; setMessage(id); setStatus(next); setSlow(false) }
  const receive = (draft: VoiceDraft) => {
    setHeard(draft.transcript); setMissing([]); setOutcome(null); heardAdds.current = draft.lineStatus !== undefined
    if (draft.notice === 'llm_off') { setMessage('modelOff'); setStatus('problem'); return }
    setMessage(null)
    if (draft.command === 'save') {
      void (onSave?.() ?? Promise.resolve('invalid' as const)).then((r) => { setMessage(r === 'saved' ? 'save.done' : r === 'refused' ? 'save.refused' : 'save.failed'); setStatus(r === 'saved' ? 'understood' : 'problem') })
      return
    }
    if (draft.command === 'post') {
      if (saveFirst && lastAudio.current) setPost({ audio: lastAudio.current }); else { setMessage('post.needsVoice'); setStatus('nothing') }
      return
    }
    const result = applyVoiceDraft(formRef.current, draft, catalog)
    if (result.form !== formRef.current) onForm(result.form)
    setOutcome(result.outcome); setMissing(result.missingPlaces ?? [])
    if (result.outcome.status === 'line_added') { const label = result.outcome.label; setLines((l) => [...l, label]) }
    const ok = ['filled', 'line_added', 'choose', 'place_only', 'by_hand'].includes(result.outcome.status)
    setStatus(ok ? 'understood' : 'nothing')
  }
  /** One request identity across upload and rejection; an answer of an older sequence is dropped. */
  const submit = async (mine: number, call: (signal: AbortSignal) => Promise<VoiceDraft>) => {
    const ctl = new AbortController()
    abort.current = ctl
    timers.current.push(window.setTimeout(() => setSlow(true), 10_000))
    timers.current.push(window.setTimeout(() => { if (seq.current === mine) { dispose(); fail('err.provider') } }, 130_000))
    try {
      const draft = await call(ctl.signal)
      if (seq.current !== mine) return
      clearTimers(); active.current = false; setSlow(false); receive(draft)
    } catch (e) {
      if (seq.current === mine) fail(voiceErrorId(e))
    }
  }
  const sendText = () => {
    if (active.current || !phrase.trim()) return
    active.current = true
    const mine = ++seq.current
    setStatus('sending'); setMessage(null); setSlow(false); setOutcome(null)
    lastAudio.current = null
    void submit(mine, (signal) => postVoiceText(phrase.trim(), lang, signal, kind))
  }
  const chooseItem = (item: VoiceItem, quantity: string) => {
    if (catalog.baseUomId(item.id) === undefined) { setOutcome({ status: 'by_hand', codes: item.code }); return }
    const r = fillVoiceItem(formRef.current, item, quantity, catalog)
    if (r.full) setOutcome({ status: 'full' })
    else {
      onForm(r.form)
      if (heardAdds.current) { const label = `${item.code} ${item.name}`.trim() + ` × ${quantity}`; setLines((l) => [...l, label]); setOutcome({ status: 'line_added', label }) }
      else setOutcome({ status: 'filled' })
    }
  }
  const stop = async (mine = seq.current, phraseLang = lang) => {
    const r = rec.current
    if (!r || mine !== seq.current) return
    rec.current = null; clearTimers(); setLevel(0); setMessage(null); setStatus('sending')
    try {
      const audio = await r.stop()
      if (seq.current !== mine) return
      lastAudio.current = audio
      await submit(mine, (signal) => postVoiceAudio(audio, phraseLang, signal, kind))
    } catch (e) {
      if (seq.current === mine) fail(e instanceof MicError ? 'mic.unavailable' : voiceErrorId(e))
    }
  }
  const speak = async () => {
    if (active.current) return
    active.current = true
    const mine = ++seq.current
    setStatus('waiting'); setMessage(null); setSlow(false); setOutcome(null)
    try {
      const detector = createPauseDetector(settings.pauseMs)
      const r = await startRecording(undefined, (db) => {
        if (seq.current !== mine) return
        const { fill, heard, stop: pause } = detector.push(db)
        setLevel(fill)
        if (heard) setMessage((m) => (m === 'hearNothing' ? null : m))
        if (pause && settings.mode === 'toggle') void stop(mine, lang)
        if (heard) quietSince.current = true
      })
      if (seq.current !== mine) { r.cancel(); return }
      rec.current = r; setStatus('listening')
      quietSince.current = false
      timers.current.push(window.setTimeout(() => void stop(mine, lang), 60_000))
      timers.current.push(window.setTimeout(() => { if (seq.current === mine && !quietSince.current) setMessage('hearNothing') }, 8_000))
    } catch (e) {
      if (seq.current !== mine) return
      const problem = e instanceof MicError ? e.problem : 'unavailable'
      if (problem === 'dismissed') { active.current = false; setStatus('ready') }
      else fail(problem === 'denied' ? 'status.blocked' : `mic.${problem}`, problem === 'denied' ? 'blocked' : 'problem')
    }
  }
  const hold = settings.mode === 'hold'
  const press = () => { if (!active.current && !busy) { heldAt.current = Date.now(); void speak() } }
  const release = () => {
    if (!heldAt.current) return
    const short = Date.now() - heldAt.current < 300
    heldAt.current = 0
    if (!active.current) return
    if (short || !rec.current) { reset(); setMessage('hold.hint') } else void stop()
  }
  const lost = () => { if (heldAt.current) { heldAt.current = 0; reset() } }
  const pick = (next: Partial<typeof settings>) => {
    setSettings((cur) => ({ ...cur, ...next }))
    if (next.mode) saveVoiceSetting('mode', next.mode)
    if (next.pauseMs) saveVoiceSetting('pause', next.pauseMs)
    if (next.windowMs) saveVoiceSetting('window', next.windowMs)
  }
  const busy = status === 'waiting' || status === 'listening' || status === 'sending'
  const Icon = ICON[status]
  const kindText = (k: string) => intl.formatMessage({ id: CATALOG_KINDS.includes(k) ? `stock.doc.kind.${k}` : `stock.voice.kind.${k === 'count' ? 'count' : 'unknown'}` })
  const outId = outcome?.status === 'wrong_kind' ? 'wrongKind' : outcome?.status === 'place_only' ? 'placeOnly' : outcome?.status === 'by_hand' ? 'byHand' : outcome?.status === 'line_added' ? 'lineAdded' : outcome?.status === 'no_quantity' ? 'noQuantity' : outcome?.status === 'not_found' ? 'notFound' : outcome?.status
  const outcomeText = outcome && outcome.status !== 'choose' ? intl.formatMessage({ id: `stock.voice.out.${outId}` }, { kind: outcome.status === 'wrong_kind' ? kindText(outcome.heardKind) : '', codes: outcome.status === 'by_hand' ? outcome.codes : '', line: outcome.status === 'line_added' ? outcome.label : '' }) : null
  const placeText = missing.length ? intl.formatMessage({ id: 'stock.voice.out.byHand' }, { codes: missing.map((p) => p.code).join(', ') }) : null
  return (
    <section className="lf-voice-panel" data-testid="voice-panel" aria-label={t('title')}>
      <p role="status" aria-live="polite" data-testid="voice-status"><Icon className="lf-icon" aria-hidden="true" /> {t(message ?? (status === 'sending' && slow ? 'status.sendingLong' : `status.${status}`))} {status === 'blocked' && t(`fix.${voiceBrowser()}`)}</p>
      {status === 'listening' && <meter className="lf-voice-panel__level" min={0} max={1} value={level} aria-label={t('level')} data-testid="voice-level" />}
      <div className="lf-voice-panel__actions">
        {status === 'listening' && !hold ? <Button variant="primary" onClick={() => void stop()} data-testid="voice-stop">{t('stop')}</Button>
          : <span className="lf-voice-panel__big" onPointerDown={hold ? press : undefined} onPointerUp={hold ? release : undefined}
            onPointerCancel={hold ? lost : undefined} onPointerLeave={hold ? lost : undefined}
            onKeyDown={hold ? (e) => { if (!e.repeat && (e.key === 'Enter' || e.key === ' ')) press() } : undefined}
            onKeyUp={hold ? (e) => { if (e.key === 'Enter' || e.key === ' ') release() } : undefined}><Button variant="secondary" disabled={busy && !(hold && status === 'listening')} onClick={hold ? undefined : () => void speak()} data-testid="voice-speak">{t(hold && status !== 'blocked' ? 'holdToSpeak' : status === 'blocked' ? 'tryAgain' : 'speak')}</Button></span>}
        <Button variant="secondary" aria-expanded={open} aria-controls={optionsId} onClick={() => setOpen((o) => !o)} data-testid="voice-options">{t('options')}</Button>
        {busy && <Button variant="secondary" onClick={reset} data-testid="voice-cancel">{t('cancel')}</Button>}
      </div>
      {open && <div id={optionsId} className="lf-voice-panel__options" data-testid="voice-options-block">
      <div role="group" aria-label={t('lang')} className="lf-voice-panel__langs">
        {(['ru', 'kk'] as const).map((l) => <Button key={l} variant="secondary" pressed={lang === l} disabled={busy} onClick={() => {
          setLang(l); try { localStorage.setItem(LANG_KEY, l) } catch { /* preference only */ }
        }} data-testid={`voice-lang-${l}`}>{t(`lang.${l}`)}</Button>)}
      </div>
      <div role="group" aria-label={t('mode')} className="lf-voice-panel__langs">
        {(['toggle', 'hold'] as VoiceMode[]).map((m) => <Button key={m} variant="secondary" pressed={settings.mode === m} disabled={busy} onClick={() => pick({ mode: m })} data-testid={`voice-mode-${m}`}>{t(`mode.${m}`)}</Button>)}
      </div>
      {!hold && <div className="lf-voice-panel__setting"><span className="lf-label" aria-hidden="true">{t('pause')}</span><div role="group" aria-label={t('pause')} className="lf-voice-panel__langs">
        {PAUSES_MS.map((ms) => <Button key={ms} variant="secondary" pressed={settings.pauseMs === ms} disabled={busy} onClick={() => pick({ pauseMs: ms })} data-testid={`voice-pause-${ms}`}>{`${ms / 1000} ${t('sec')}`}</Button>)}
      </div></div>}
      {saveFirst && <div className="lf-voice-panel__setting"><span className="lf-label" aria-hidden="true">{t('post.window')}</span><div role="group" aria-label={t('post.window')} className="lf-voice-panel__langs">
        {WINDOWS_MS.map((ms) => <Button key={ms} variant="secondary" pressed={settings.windowMs === ms} disabled={busy} onClick={() => pick({ windowMs: ms })} data-testid={`voice-window-${ms}`}>{`${ms / 1000} ${t('sec')}`}</Button>)}
      </div></div>}
      {saveFirst && <Button variant="secondary" disabled={busy} onClick={() => setPost({ audio: null, practice: POST_PRACTICE[lang] })} data-testid="voice-train-post">{t('post.train')}</Button>}
      <Field label={t('typed')}><input type="text" value={phrase} onChange={(e) => setPhrase(e.target.value)} data-testid="voice-typed" /></Field>
      <Button variant="secondary" disabled={busy || !phrase.trim()} onClick={sendText} data-testid="voice-typed-send">{t('typed.send')}</Button>
      <p className="lf-hint" data-testid="voice-hint">{t('hint')} <q>{VOICE_EXAMPLES[lang][kind === 'count' ? 'quick_count' : kind] ?? VOICE_EXAMPLES[lang]['receipt']}</q> {t('hint.fills')}</p>
      {(intl.locale !== 'ru' || lang === 'kk') && <p className="lf-hint" data-testid="voice-kk-draft">{t('draft')}</p>}
      </div>}
      {post && <PostVoiceDialog lang={lang} audio={post.audio} practice={post.practice} saveFirst={saveFirst ?? (() => Promise.resolve(null))} pauseMs={settings.pauseMs} windowMs={settings.windowMs} onClose={(done) => { const real = post.practice === undefined; setPost(null); if (real) onPostClosed?.(done) }} />}
      {outcomeText && <p data-testid="voice-outcome">{outcomeText}</p>}
      {placeText && <p data-testid="voice-place-by-hand">{placeText}</p>}
      {outcome?.status === 'choose' && (
        <div role="group" aria-label={t('choose')} data-testid="voice-choose">
          <p>{t('choose')}</p>
          {outcome.items.map((it) => <Button key={it.id} variant="secondary" onClick={() => chooseItem(it, outcome.quantity)}>{`${it.code} ${it.name}`.trim()}</Button>)}
        </div>
      )}
      {lines.length > 0 && <ul data-testid="voice-lines" aria-label={t('lines')}>{lines.map((l, i) => <li key={i}>{l}</li>)}</ul>}
      {(heard || open) && <p data-testid="voice-heard"><strong>{t('heard')}:</strong> {heard || t('heard.none')}</p>}
    </section>
  )
}
