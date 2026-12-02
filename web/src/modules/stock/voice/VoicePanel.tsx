/** VoicePanel — T-3563 (docs/sr8-web-form-voice.md A5-A7): voice input of the stock document form. One status line
 *  (word and icon), the language (remembered), Speak / Stop / Cancel, a typed phrase, "I heard", the example hint and
 *  the fix text of a refused microphone. Level bar, auto-stop and modes are part 4. Nothing is saved: a draft only
 *  fills the form (applyVoiceDraft). The microphone is asked after a tap only. */
import { useEffect, useRef, useState } from 'react'
import { useIntl } from 'react-intl'
import { AlertTriangle, Check, Loader2, Mic, MicOff } from 'lucide-react'
import { Banner } from '@/components/ui/Banner'
import { Button } from '@/components/ui/Button'
import { Field } from '@/components/ui/Field'
import { useUiLocaleStore } from '@/i18n/uiLocaleStore'
import type { FormState } from '../documents/documentsModel'
import { applyVoiceDraft, fillVoiceItem, type VoiceCatalog, type VoiceDraft, type VoiceItem, type VoiceOutcome, type VoicePlace } from './applyVoiceDraft'
import { MicError, queryMicPermission, startRecording, type Recording } from './recorder'
import { VOICE_EXAMPLES } from './voiceStrings'
import { postVoiceAudio, postVoiceText, voiceErrorId, type VoiceLang } from './voice.api'

export const VOICE_KINDS = ['receipt', 'issue', 'transfer']
const LANG_KEY = 'letflow.voice_lang'
const MAX_RECORD_MS = 60_000
const SLOW_MS = 10_000
const GIVE_UP_MS = 130_000
/** Kinds with a text in the document catalog; the server may also answer 'unknown' or 'count'. */
const KNOWN_KINDS = ['receipt', 'issue', 'write_off', 'transfer', 'hand_over', 'return', 'opening', 'quick_count', 'inspection']

type Status = 'ready' | 'waiting' | 'listening' | 'sending' | 'understood' | 'nothing' | 'problem' | 'blocked'
const STATUS_ICON = { ready: Mic, waiting: Loader2, listening: Mic, sending: Loader2, understood: Check, nothing: AlertTriangle, problem: AlertTriangle, blocked: MicOff } as const

/** Saved choice, else the screen language if ru/kk, else the first ru/kk of the browser languages, else ru. */
export function defaultVoiceLang(uiLocale: string): VoiceLang {
  try {
    const saved = window.localStorage.getItem(LANG_KEY)
    if (saved === 'ru' || saved === 'kk') return saved
  } catch { /* storage unavailable */ }
  const pick = [uiLocale, ...(navigator.languages ?? [])].map((l) => l.slice(0, 2)).find((l) => l === 'ru' || l === 'kk')
  return (pick as VoiceLang | undefined) ?? 'ru'
}

/** Which fix text fits this browser (A5). */
export function fixTextId(ua = navigator.userAgent): string {
  if (/iPhone|iPad|iPod/.test(ua)) return 'stock.voice.fix.iphone'
  if (/Android/.test(ua)) return 'stock.voice.fix.android'
  if (/Firefox/.test(ua)) return 'stock.voice.fix.firefox'
  if (/Chrome|Chromium|Edg\//.test(ua)) return 'stock.voice.fix.desktop'
  if (/Macintosh.*Safari/.test(ua)) return 'stock.voice.fix.mac'
  return 'stock.voice.fix.other'
}

interface Props {
  form: FormState
  onForm: (next: FormState) => void
  catalog: VoiceCatalog
}

export function VoicePanel({ form, onForm, catalog }: Props) {
  const intl = useIntl()
  const t = (id: string) => intl.formatMessage({ id })
  const uiLocale = useUiLocaleStore((s) => s.choice) ?? intl.locale
  const [lang, setLang] = useState<VoiceLang>(() => defaultVoiceLang(uiLocale))
  const [status, setStatus] = useState<Status>('ready')
  const [slow, setSlow] = useState(false)
  const [messageId, setMessageId] = useState<string | null>(null)
  const [outcome, setOutcome] = useState<VoiceOutcome | null>(null)
  const [heard, setHeard] = useState('')
  const [phrase, setPhrase] = useState('')
  const [missing, setMissing] = useState<VoicePlace[]>([])
  const rec = useRef<Recording | null>(null)
  const seq = useRef(0) // a newer start, a cancel, a kind change or an unmount drops an older answer
  const starting = useRef(false)
  const abort = useRef<AbortController | null>(null)
  const dropRequest = () => { abort.current?.abort(); abort.current = null }
  const formRef = useRef(form)
  formRef.current = form
  const timers = useRef<number[]>([])
  const clearTimers = () => { timers.current.forEach((id) => window.clearTimeout(id)); timers.current = [] }

  useEffect(() => { void queryMicPermission().then((s) => { if (s === 'denied') setStatus('blocked') }) }, [])
  useEffect(() => () => { seq.current += 1; rec.current?.cancel(); clearTimers(); abort.current?.abort() }, [])
  useEffect(() => { seq.current += 1; dropRequest(); setOutcome(null) }, [form.kind])

  const chooseLang = (l: VoiceLang) => {
    setLang(l)
    try { window.localStorage.setItem(LANG_KEY, l) } catch { /* storage unavailable */ }
  }
  const fail = (id: string, next: Status = 'problem') => { clearTimers(); setSlow(false); setMessageId(id); setStatus(next) }

  const receive = (draft: VoiceDraft) => {
    clearTimers()
    setSlow(false)
    setHeard(draft.transcript ?? '')
    if (draft.notice === 'llm_off') { // heard, not analysed: nothing is applied, only this text
      setOutcome(null); setMissing([]); setMessageId('stock.voice.out.llmOff'); setStatus('problem')
      return
    }
    const otherUnknown = draft.kind !== formRef.current.kind && !KNOWN_KINDS.includes(draft.kind)
    const result = otherUnknown ? { form: formRef.current, outcome: { status: 'nothing' } as VoiceOutcome, missingPlaces: [] } : applyVoiceDraft(formRef.current, draft, catalog)
    if (result.form !== formRef.current) onForm(result.form)
    setOutcome(result.outcome)
    setMissing(result.missingPlaces ?? [])
    setMessageId(null)
    setStatus(result.outcome.status === 'filled' || result.outcome.status === 'choose' || result.outcome.status === 'place_only' || result.outcome.status === 'by_hand' ? 'understood' : 'nothing')
  }

  const send = async (call: (signal: AbortSignal) => Promise<VoiceDraft>) => {
    const mine = ++seq.current
    dropRequest()
    const ctl = new AbortController()
    abort.current = ctl
    setStatus('sending'); setMessageId(null); setOutcome(null)
    timers.current.push(window.setTimeout(() => setSlow(true), SLOW_MS))
    timers.current.push(window.setTimeout(() => { if (seq.current === mine) { seq.current += 1; ctl.abort(); fail('stock.voice.err.provider') } }, GIVE_UP_MS))
    try {
      const draft = await call(ctl.signal)
      if (seq.current === mine) receive(draft)
    } catch (e) {
      if (seq.current === mine) fail(voiceErrorId(e))
    }
  }

  const speak = async () => {
    if (starting.current || rec.current || status === 'sending') return
    starting.current = true
    const mine = ++seq.current
    setStatus('waiting'); setMessageId(null)
    try {
      const r = await startRecording()
      if (seq.current !== mine) { r.cancel(); return }
      rec.current = r
      setStatus('listening')
      timers.current.push(window.setTimeout(() => void stop(), MAX_RECORD_MS))
    } catch (e) {
      if (seq.current !== mine) return
      const problem = e instanceof MicError ? e.problem : 'unavailable'
      if (problem === 'denied') fail('', 'blocked')
      else if (problem === 'dismissed') { setStatus('ready') }
      else fail(`stock.voice.mic.${problem}`)
    } finally {
      starting.current = false
    }
  }

  const stop = async () => {
    const r = rec.current
    if (!r) return
    rec.current = null
    clearTimers()
    setStatus('sending')
    const mine = ++seq.current // a Cancel or an unmount during r.stop() makes this answer stale
    try {
      const audio = await r.stop()
      if (seq.current !== mine) return
      await send((signal) => postVoiceAudio(audio, lang, signal))
    } catch (e) {
      if (seq.current === mine) fail(e instanceof MicError ? 'stock.voice.mic.unavailable' : voiceErrorId(e))
    }
  }

  const cancel = () => {
    seq.current += 1
    dropRequest()
    rec.current?.cancel()
    rec.current = null
    clearTimers()
    setSlow(false); setMessageId(null); setStatus('ready')
  }

  const chooseItem = (item: VoiceItem, quantity: string) => {
    if (catalog.baseUomId(item.id) === undefined) { setOutcome({ status: 'by_hand', codes: item.code }); return }
    const r = fillVoiceItem(formRef.current, item, quantity, catalog)
    if (r.full) setOutcome({ status: 'full' })
    else { onForm(r.form); setOutcome({ status: 'filled' }) }
  }

  const Icon = STATUS_ICON[status]
  const label = status === 'sending' && slow ? 'sendingLong' : status
  const busy = status === 'waiting' || status === 'sending'
  const active = busy || status === 'listening' // language and typed phrase wait for the recording to end
  const outcomeText = outcome && outcome.status !== 'choose'
    ? intl.formatMessage({ id: `stock.voice.out.${outcome.status === 'wrong_kind' ? 'wrongKind' : outcome.status === 'place_only' ? 'placeOnly' : outcome.status === 'by_hand' ? 'byHand' : outcome.status}` }, { kind: outcome.status === 'wrong_kind' ? t(`stock.doc.kind.${outcome.heardKind}`) : '', codes: outcome.status === 'by_hand' ? outcome.codes : '' })
    : null
  const placeText = missing.length ? intl.formatMessage({ id: 'stock.voice.out.byHand' }, { codes: missing.map((p) => p.code).join(', ') }) : null

  return (
    <section className="lf-voice-panel" data-testid="voice-panel" aria-label={t('stock.voice.title')}>
      <p role="status" aria-live="polite" data-testid="voice-status" className="lf-voice-panel__status">
        <Icon className="lf-icon" aria-hidden="true" /> {t(`stock.voice.status.${label}`)}
      </p>
      <div className="lf-voice-panel__row">
        {status === 'listening' ? (
          <>
            <Button variant="primary" onClick={() => void stop()} data-testid="voice-stop">{t('stock.voice.stop')}</Button>
            <Button variant="secondary" onClick={cancel} data-testid="voice-cancel">{t('stock.voice.cancel')}</Button>
          </>
        ) : (
          <>
            <Button variant="primary" icon={<Mic className="lf-icon" aria-hidden="true" />} disabled={busy} onClick={() => void speak()} data-testid="voice-speak">
              {t(status === 'blocked' ? 'stock.voice.tryAgain' : 'stock.voice.speak')}
            </Button>
            {busy && status === 'sending' && <Button variant="secondary" onClick={cancel} data-testid="voice-cancel">{t('stock.voice.cancel')}</Button>}
          </>
        )}
        <div role="group" aria-label={t('stock.voice.lang')} className="lf-voice-panel__langs">
          {(['ru', 'kk'] as const).map((l) => (
            <Button key={l} variant="secondary" pressed={lang === l} disabled={active} onClick={() => chooseLang(l)} data-testid={`voice-lang-${l}`}>{t(`stock.voice.lang.${l}`)}</Button>
          ))}
        </div>
      </div>
      {status === 'blocked' && <div data-testid="voice-fix"><Banner tone="warning">{t(fixTextId())}</Banner></div>}
      {messageId && <div data-testid="voice-message"><Banner tone={status === 'problem' ? 'danger' : 'info'}>{t(messageId)}</Banner></div>}
      {outcomeText && <p data-testid="voice-outcome">{outcomeText}</p>}
      {placeText && <p data-testid="voice-place-by-hand">{placeText}</p>}
      {outcome?.status === 'choose' && (
        <div role="group" aria-label={t('stock.voice.choose')} data-testid="voice-choose">
          <p>{t('stock.voice.choose')}</p>
          {outcome.items.map((it) => (
            <Button key={it.id} variant="secondary" onClick={() => chooseItem(it, outcome.quantity)}>{`${it.code} ${it.name}`.trim()}</Button>
          ))}
        </div>
      )}
      <Field label={t('stock.voice.typed')}>
        <input type="text" value={phrase} onChange={(e) => setPhrase(e.target.value)} data-testid="voice-typed" />
      </Field>
      <Button variant="secondary" disabled={active || phrase.trim() === ''} onClick={() => void send((signal) => postVoiceText(phrase.trim(), lang, signal))} data-testid="voice-typed-send">
        {t('stock.voice.typed.send')}
      </Button>
      <p data-testid="voice-heard"><strong>{t('stock.voice.heard')}:</strong> {heard || t('stock.voice.heard.none')}</p>
      <p className="lf-hint" data-testid="voice-hint">{t('stock.voice.hint')} <q>{VOICE_EXAMPLES[lang][form.kind] ?? VOICE_EXAMPLES[lang].receipt}</q> {t('stock.voice.hint.fills')}</p>
      {(intl.locale === 'kk' || lang === 'kk') && <p className="lf-hint" data-testid="voice-kk-draft">{t('stock.voice.kkDraft')}</p>}
    </section>
  )
}
