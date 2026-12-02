/** T-3669: recording/status slice of T-3563. Audio stays local until Stop; this slice never fills or saves a form. */
import { useCallback, useEffect, useRef, useState } from 'react'
import { useIntl } from 'react-intl'
import { AlertTriangle, Check, Loader2, Mic, MicOff } from 'lucide-react'
import { Button } from '@/components/ui/Button'
import { MicError, queryMicPermission, startRecording, type Recording } from './recorder'
import { PAUSES_MS, createPauseDetector, loadVoiceSettings, saveVoiceSetting, type VoiceMode } from './voiceLevel'
import { postVoiceAudio, voiceErrorId, type VoiceLang } from './voice.api'
const LANG_KEY = 'letflow.voice_lang'
const ICON = { ready: Mic, waiting: Loader2, listening: Mic, sending: Loader2, received: Check, problem: AlertTriangle, blocked: MicOff }
type Status = keyof typeof ICON
export function defaultVoiceLang(locale: string): VoiceLang {
  try {
    const saved = localStorage.getItem(LANG_KEY)
    if (saved === 'ru' || saved === 'kk') return saved
  } catch { /* preference storage must not block recording */ }
  return [locale, ...(navigator.languages ?? [])].map((l) => l.slice(0, 2)).find((l): l is VoiceLang => l === 'ru' || l === 'kk') ?? 'ru'
}
export function VoicePanel({ kind }: { kind: string }) {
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
  const seq = useRef(0)
  const rec = useRef<Recording | null>(null)
  const abort = useRef<AbortController | null>(null)
  const active = useRef(false)
  const timers = useRef<number[]>([])
  const clearTimers = useCallback(() => { timers.current.forEach(window.clearTimeout); timers.current = [] }, [])
  const dispose = useCallback(() => {
    seq.current += 1; abort.current?.abort(); rec.current?.cancel(); rec.current = null; active.current = false; clearTimers()
  }, [clearTimers])
  const reset = useCallback(() => { dispose(); setStatus('ready'); setMessage(null); setSlow(false); setLevel(0) }, [dispose])
  useEffect(() => {
    reset()
    const mine = seq.current
    void queryMicPermission().then((p) => { if (seq.current === mine && p === 'denied') setStatus('blocked') })
    return dispose
  }, [kind, reset, dispose])
  const fail = (id: string, next: Status = 'problem') => { clearTimers(); setLevel(0); active.current = false; setMessage(id); setStatus(next); setSlow(false) }
  const stop = async (mine = seq.current, phraseLang = lang) => {
    const r = rec.current
    if (!r || mine !== seq.current) return
    rec.current = null; clearTimers(); setLevel(0); setMessage(null); setStatus('sending')
    try {
      const audio = await r.stop()
      if (seq.current !== mine) return
      const ctl = new AbortController() // one identity across recorder finalization, upload and rejection
      abort.current = ctl
      timers.current.push(window.setTimeout(() => setSlow(true), 10_000))
      timers.current.push(window.setTimeout(() => { if (seq.current === mine) { dispose(); fail('err.provider') } }, 130_000))
      const draft = await postVoiceAudio(audio, phraseLang, ctl.signal)
      if (seq.current !== mine) return
      clearTimers(); active.current = false; setSlow(false)
      setStatus(draft.notice === 'llm_off' ? 'problem' : 'received'); setMessage(draft.notice === 'llm_off' ? 'modelOff' : null)
    } catch (e) {
      if (seq.current === mine) fail(e instanceof MicError ? 'mic.unavailable' : voiceErrorId(e))
    }
  }
  const speak = async () => {
    if (active.current) return
    active.current = true
    const mine = ++seq.current
    setStatus('waiting'); setMessage(null); setSlow(false)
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
  }
  const busy = status === 'waiting' || status === 'listening' || status === 'sending'
  const Icon = ICON[status]
  return (
    <section className="lf-voice-panel" data-testid="voice-panel" aria-label={t('title')}>
      <p role="status" aria-live="polite" data-testid="voice-status"><Icon className="lf-icon" aria-hidden="true" /> {t(message ?? (status === 'sending' && slow ? 'status.sendingLong' : `status.${status}`))} {status === 'blocked' && t('fix.other')}</p>
      {status === 'listening' && <meter className="lf-voice-panel__level" min={0} max={1} value={level} aria-label={t('level')} data-testid="voice-level" />}
      <div className="lf-voice-panel__actions">
        {status === 'listening' && !hold ? <Button variant="primary" onClick={() => void stop()} data-testid="voice-stop">{t('stop')}</Button>
          : <span className="lf-voice-panel__big" onPointerDown={hold ? press : undefined} onPointerUp={hold ? release : undefined}
            onPointerCancel={hold ? lost : undefined} onPointerLeave={hold ? lost : undefined}
            onKeyDown={hold ? (e) => { if (!e.repeat && (e.key === 'Enter' || e.key === ' ')) press() } : undefined}
            onKeyUp={hold ? (e) => { if (e.key === 'Enter' || e.key === ' ') release() } : undefined}><Button variant="primary" size="lg" disabled={busy && !(hold && status === 'listening')} onClick={hold ? undefined : () => void speak()} data-testid="voice-speak">{t(hold && status !== 'blocked' ? 'holdToSpeak' : status === 'blocked' ? 'tryAgain' : 'speak')}</Button></span>}
        {busy && <Button variant="secondary" onClick={reset} data-testid="voice-cancel">{t('cancel')}</Button>}
      </div>
      <div role="group" aria-label={t('lang')} className="lf-voice-panel__langs">
        {(['ru', 'kk'] as const).map((l) => <Button key={l} variant="secondary" pressed={lang === l} disabled={busy} onClick={() => {
          setLang(l); try { localStorage.setItem(LANG_KEY, l) } catch { /* preference only */ }
        }} data-testid={`voice-lang-${l}`}>{t(`lang.${l}`)}</Button>)}
      </div>
      <div role="group" aria-label={t('mode')} className="lf-voice-panel__langs">
        {(['toggle', 'hold'] as VoiceMode[]).map((m) => <Button key={m} variant="secondary" pressed={settings.mode === m} disabled={busy} onClick={() => pick({ mode: m })} data-testid={`voice-mode-${m}`}>{t(`mode.${m}`)}</Button>)}
      </div>
      {!hold && <div role="group" aria-label={t('pause')} className="lf-voice-panel__langs">
        {PAUSES_MS.map((ms) => <Button key={ms} variant="secondary" pressed={settings.pauseMs === ms} disabled={busy} onClick={() => pick({ pauseMs: ms })} data-testid={`voice-pause-${ms}`}>{`${ms / 1000} ${t('sec')}`}</Button>)}
      </div>}
      {(intl.locale !== 'ru' || lang === 'kk') && <p className="lf-hint">{t('draft')}</p>}
    </section>
  )
}
