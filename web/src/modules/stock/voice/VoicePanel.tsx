/** T-3669/T-3670: recording, typed phrase, "I heard" and the fill of the form from the draft (never saves). */
import { useCallback, useEffect, useRef, useState } from 'react'
import { useIntl } from 'react-intl'
import { AlertTriangle, Check, Loader2, Mic, MicOff } from 'lucide-react'
import { Button } from '@/components/ui/Button'
import { Field } from '@/components/ui/Field'
import type { FormState } from '../documents/documentsModel'
import { applyVoiceDraft, fillVoiceItem, type VoiceCatalog, type VoiceItem, type VoiceOutcome, type VoicePlace } from './applyVoiceDraft'
import { VOICE_EXAMPLES } from './voiceStrings'
import { MicError, queryMicPermission, startRecording, type Recording } from './recorder'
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
interface Props { kind: string; form: FormState; onForm: (next: FormState) => void; catalog: VoiceCatalog }
export function VoicePanel({ kind, form, onForm, catalog }: Props) {
  const intl = useIntl()
  const t = (id: string) => intl.formatMessage({ id: `stock.voice.${id}` })
  const [lang, setLang] = useState(() => defaultVoiceLang(intl.locale))
  const [status, setStatus] = useState<Status>('ready')
  const [message, setMessage] = useState<string | null>(null)
  const [slow, setSlow] = useState(false)
  const [outcome, setOutcome] = useState<VoiceOutcome | null>(null)
  const [heard, setHeard] = useState('')
  const [phrase, setPhrase] = useState('')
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
  const reset = useCallback(() => { dispose(); setStatus('ready'); setMessage(null); setSlow(false); setOutcome(null) }, [dispose])
  useEffect(() => {
    reset()
    const mine = seq.current
    void queryMicPermission().then((p) => { if (seq.current === mine && p === 'denied') setStatus('blocked') })
    return dispose
  }, [kind, reset, dispose])
  const fail = (id: string, next: Status = 'problem') => { clearTimers(); active.current = false; setMessage(id); setStatus(next); setSlow(false) }
  const receive = (draft: VoiceDraft) => {
    setHeard(draft.transcript); setMissing([]); setOutcome(null); heardAdds.current = draft.lineStatus !== undefined
    if (draft.notice === 'llm_off') { setMessage('modelOff'); setStatus('problem'); return }
    setMessage(null)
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
    rec.current = null; clearTimers(); setStatus('sending')
    try {
      const audio = await r.stop()
      if (seq.current !== mine) return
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
      const r = await startRecording()
      if (seq.current !== mine) { r.cancel(); return }
      rec.current = r; setStatus('listening')
      timers.current.push(window.setTimeout(() => void stop(mine, lang), 60_000))
    } catch (e) {
      if (seq.current !== mine) return
      const problem = e instanceof MicError ? e.problem : 'unavailable'
      if (problem === 'dismissed') { active.current = false; setStatus('ready') }
      else fail(problem === 'denied' ? 'status.blocked' : `mic.${problem}`, problem === 'denied' ? 'blocked' : 'problem')
    }
  }
  const busy = status === 'waiting' || status === 'listening' || status === 'sending'
  const Icon = ICON[status]
  const kindText = (k: string) => intl.formatMessage({ id: CATALOG_KINDS.includes(k) ? `stock.doc.kind.${k}` : `stock.voice.kind.${k === 'count' ? 'count' : 'unknown'}` })
  const outId = outcome?.status === 'wrong_kind' ? 'wrongKind' : outcome?.status === 'place_only' ? 'placeOnly' : outcome?.status === 'by_hand' ? 'byHand' : outcome?.status === 'line_added' ? 'lineAdded' : outcome?.status === 'no_quantity' ? 'noQuantity' : outcome?.status === 'not_found' ? 'notFound' : outcome?.status
  const outcomeText = outcome && outcome.status !== 'choose' ? intl.formatMessage({ id: `stock.voice.out.${outId}` }, { kind: outcome.status === 'wrong_kind' ? kindText(outcome.heardKind) : '', codes: outcome.status === 'by_hand' ? outcome.codes : '', line: outcome.status === 'line_added' ? outcome.label : '' }) : null
  const placeText = missing.length ? intl.formatMessage({ id: 'stock.voice.out.byHand' }, { codes: missing.map((p) => p.code).join(', ') }) : null
  return (
    <section className="lf-voice-panel" data-testid="voice-panel" aria-label={t('title')}>
      <p role="status" aria-live="polite" data-testid="voice-status"><Icon className="lf-icon" aria-hidden="true" /> {t(message ?? (status === 'sending' && slow ? 'status.sendingLong' : `status.${status}`))} {status === 'blocked' && t('fix.other')}</p>
      <div className="lf-voice-panel__actions">
        {status === 'listening' ? <Button variant="primary" onClick={() => void stop()} data-testid="voice-stop">{t('stop')}</Button>
          : <Button variant="primary" disabled={busy} onClick={() => void speak()} data-testid="voice-speak">{t(status === 'blocked' ? 'tryAgain' : 'speak')}</Button>}
        {busy && <Button variant="secondary" onClick={reset} data-testid="voice-cancel">{t('cancel')}</Button>}
      </div>
      <div role="group" aria-label={t('lang')} className="lf-voice-panel__langs">
        {(['ru', 'kk'] as const).map((l) => <Button key={l} variant="secondary" pressed={lang === l} disabled={busy} onClick={() => {
          setLang(l); try { localStorage.setItem(LANG_KEY, l) } catch { /* preference only */ }
        }} data-testid={`voice-lang-${l}`}>{t(`lang.${l}`)}</Button>)}
      </div>
      {outcomeText && <p data-testid="voice-outcome">{outcomeText}</p>}
      {placeText && <p data-testid="voice-place-by-hand">{placeText}</p>}
      {outcome?.status === 'choose' && (
        <div role="group" aria-label={t('choose')} data-testid="voice-choose">
          <p>{t('choose')}</p>
          {outcome.items.map((it) => <Button key={it.id} variant="secondary" onClick={() => chooseItem(it, outcome.quantity)}>{`${it.code} ${it.name}`.trim()}</Button>)}
        </div>
      )}
      {lines.length > 0 && <ul data-testid="voice-lines" aria-label={t('lines')}>{lines.map((l, i) => <li key={i}>{l}</li>)}</ul>}
      <Field label={t('typed')}><input type="text" value={phrase} onChange={(e) => setPhrase(e.target.value)} data-testid="voice-typed" /></Field>
      <Button variant="secondary" disabled={busy || !phrase.trim()} onClick={sendText} data-testid="voice-typed-send">{t('typed.send')}</Button>
      <p data-testid="voice-heard"><strong>{t('heard')}:</strong> {heard || t('heard.none')}</p>
      <p className="lf-hint" data-testid="voice-hint">{t('hint')} <q>{VOICE_EXAMPLES[lang][kind] ?? VOICE_EXAMPLES[lang]['receipt']}</q> {t('hint.fills')}</p>
      {(intl.locale !== 'ru' || lang === 'kk') && <p className="lf-hint" data-testid="voice-kk-draft">{t('draft')}</p>}
    </section>
  )
}
