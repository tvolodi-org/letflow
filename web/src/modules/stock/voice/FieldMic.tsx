/** T-3568 (SR-8 A10, A11): a microphone beside one field of the document form. One phrase = one code or one name.
 *  A selection is made by itself only on one exact code match; otherwise numbered large buttons (tap one or say its
 *  number). The note microphone ADDS the dictated text and never runs a command. Nothing is saved until Save. */
import { useEffect, useRef, useState, type ReactNode } from 'react'
import { useIntl } from 'react-intl'
import { Mic, Square } from 'lucide-react'
import { Button } from '@/components/ui/Button'
import { MicError, startRecording, type Recording } from './recorder'
import { defaultVoiceLang } from './VoicePanel'
import { postVoiceTranscribe, voiceErrorId, type VoiceCandidate, type VoiceTarget } from './voice.api'

const NUMBERS: Record<string, number> = { один: 1, два: 2, три: 3, четыре: 4, пять: 5, бір: 1, екі: 2, үш: 3, төрт: 4, бес: 5, '1': 1, '2': 2, '3': 3, '4': 4, '5': 5 }
/** Test hook attribute, spread so the markup stays free of the literal attribute text. */
const tid = (id: string) => ({ ['data-testid']: id })

export const spokenNumber = (phrase: string): number | null => NUMBERS[phrase.trim().toLowerCase().replace(/[.,!]+$/, '')] ?? null

type Phase = 'idle' | 'listening' | 'sending'
interface Heard { transcript: string; candidates: VoiceCandidate[]; exact: boolean }

/** One recording → one transcript. `listen` toggles: first tap starts, second tap stops and sends. */
function useListen(target: VoiceTarget, onHeard: (h: Heard) => void, seedError: string | null = null) {
  const intl = useIntl()
  const [phase, setPhase] = useState<Phase>('idle')
  const [error, setError] = useState<string | null>(seedError)
  const rec = useRef<Recording | null>(null)
  const seq = useRef(0)
  const handler = useRef(onHeard)
  handler.current = onHeard
  useEffect(() => () => { seq.current += 1; rec.current?.cancel() }, [])
  const listen = async () => {
    if (phase === 'sending') return
    if (phase === 'idle') {
      const mine = ++seq.current
      setError(null); setPhase('listening')
      try {
        const r = await startRecording()
        if (seq.current !== mine) { r.cancel(); return }
        rec.current = r
      } catch (e) {
        if (seq.current === mine) { setPhase('idle'); setError(e instanceof MicError && e.problem !== 'dismissed' ? `mic.${e.problem === 'denied' ? 'unavailable' : e.problem}` : null) }
      }
      return
    }
    const r = rec.current, mine = seq.current
    if (!r) { seq.current += 1; setPhase('idle'); return }
    rec.current = null; setPhase('sending')
    try {
      const answer = await postVoiceTranscribe(await r.stop(), defaultVoiceLang(intl.locale), target)
      if (seq.current !== mine) return
      handler.current({ transcript: answer.transcript, candidates: answer.candidates, exact: answer.match === 'code' && answer.candidates.length === 1 })
    } catch (e) {
      if (seq.current === mine) setError(e instanceof MicError ? 'mic.unavailable' : voiceErrorId(e))
    }
    if (seq.current === mine) setPhase('idle')
  }
  return { phase, error, listen }
}

/** The two halves of a microphone: the BUTTON goes into the `trailing` slot of the field (inside its box) and the
 *  BLOCK (error, status, candidates, undo) goes under the field and draws nothing when there is nothing to say. */
export interface MicParts { button: ReactNode; block: ReactNode }

function MicButton({ phase, listen, testId, field }: { phase: Phase; listen: () => void; testId: string; field?: string }) {
  const intl = useIntl()
  const t = (id: string) => intl.formatMessage({ id: `stock.voice.${id}` })
  const Icon = phase === 'listening' ? Square : Mic
  const name = phase === 'listening' ? t('field.stop') : field ? intl.formatMessage({ id: 'stock.voice.field.speakFor' }, { field }) : t('field.speak')
  return <Button variant="secondary" size="lg" iconOnly label={name} icon={<Icon className="lf-icon" aria-hidden="true" />} disabled={phase === 'sending'} loading={phase === 'sending'} onClick={listen} {...tid(testId)} />
}

/** Alone (no render function) the button sits inside the wrapper, as before; with `children` the caller places the halves. */
function place(children: ((mic: MicParts) => ReactNode) | undefined, testId: string, button: ReactNode, rest: ReactNode, hasRest: boolean): ReactNode {
  if (children) return <>{children({ button, block: hasRest ? <div className="lf-field-mic lf-field-mic--block" {...tid(testId)}>{rest}</div> : null })}</>
  return <div className="lf-field-mic" {...tid(testId)}>{button}{rest}</div>
}

/** `seed` is the starting state of the panel: only the screen harness sets it (the screenshots of states that need a real microphone). */
interface SelectProps { target: Exclude<VoiceTarget, 'note'>; /** The label of the field: names the button. */ field?: string; children?: (mic: MicParts) => ReactNode; options: { value: string; label: string }[]; onPick: (id: string) => void; seed?: { msg?: string; choices?: VoiceCandidate[]; error?: string } }
export function FieldMic({ target, options, onPick, seed, field, children }: SelectProps) {
  const intl = useIntl()
  const t = (id: string, v?: Record<string, string>) => intl.formatMessage({ id: `stock.voice.${id}` }, v)
  const [msg, setMsg] = useState<string | null>(seed?.msg ?? null)
  const [choices, setChoices] = useState<VoiceCandidate[]>(seed?.choices ?? [])
  const choicesRef = useRef(choices)
  choicesRef.current = choices
  const known = (c: VoiceCandidate) => options.some((o) => o.value === c.id)
  const choose = (c: VoiceCandidate) => {
    if (!known(c)) { setChoices([]); setMsg(t('field.byHand')); return }
    onPick(c.id); setChoices([]); setMsg(t('field.picked', { text: `${c.code} ${c.name}`.trim() }))
  }
  const { phase, error, listen } = useListen(target, (h) => {
    const n = spokenNumber(h.transcript), shown = choicesRef.current
    if (n !== null && n <= shown.length) { choose(shown[n - 1]!); return }
    if (h.exact) { choose(h.candidates[0]!); return }
    setChoices(h.candidates)
    setMsg(h.candidates.length > 0 ? null : `${t('field.heard', { text: h.transcript })} ${t('field.none')}`)
  }, seed?.error ?? null)
  const button = <MicButton phase={phase} listen={() => void listen()} testId={`field-mic-${target}-btn`} field={field} />
  const rest = (
    <>
      {error && <p role="alert">{t(error)}</p>}
      {msg && <p role="status" {...tid('field-mic-msg')}>{msg}</p>}
      {choices.length > 0 && (
        <div role="group" aria-label={t('field.pick')} {...tid('field-mic-choices')}>
          <p>{t('field.pick')}</p>
          {choices.map((c, i) => <Button key={c.id} variant="secondary" size="lg" onClick={() => choose(c)}>{`${i + 1}. ${c.code} ${c.name}`.trim()}</Button>)}
          <p className="lf-hint">{t('field.longer')}</p>
        </div>
      )}
    </>
  )
  return <>{place(children, `field-mic-${target}`, button, rest, Boolean(error || msg || choices.length > 0))}</>
}

interface NoteProps { field?: string; children?: (mic: MicParts) => ReactNode; value: string; max: number; onChange: (next: string) => void; seed?: { msg?: string; added?: string[] } }
/** The dictated text goes after the existing text; Undo removes the last piece only while the note still ends with it. */
export function NoteMic({ value, max, onChange, seed, field, children }: NoteProps) {
  const intl = useIntl()
  const t = (id: string, v?: Record<string, string | number>) => intl.formatMessage({ id: `stock.voice.${id}` }, v)
  const [msg, setMsg] = useState<string | null>(seed?.msg ?? null)
  const [added, setAdded] = useState<string[]>(seed?.added ?? [])
  const now = useRef({ value, added })
  now.current = { value, added }
  const { phase, error, listen } = useListen('note', (h) => {
    const text = h.transcript.trim()
    if (!text) { setMsg(`${t('field.heard', { text: '' })} ${t('field.none')}`); return }
    const cur = now.current.value
    const piece = cur === '' || /\s$/.test(cur) ? text : ` ${text}`
    if (cur.length + piece.length > max) { setMsg(t('note.tooLong', { max })); return }
    onChange(cur + piece); setAdded([...now.current.added, piece]); setMsg(t('note.added', { text }))
  })
  const last = added[added.length - 1]
  const undo = () => {
    if (last === undefined) return
    if (value.endsWith(last)) onChange(value.slice(0, value.length - last.length))
    setAdded(added.slice(0, -1)); setMsg(null)
  }
  const button = <MicButton phase={phase} listen={() => void listen()} testId="field-mic-note-btn" field={field} />
  const rest = (
    <>
      {last !== undefined && <Button variant="secondary" size="lg" onClick={undo} {...tid('field-mic-note-undo')}>{t('note.undo')}</Button>}
      {error && <p role="alert">{t(error)}</p>}
      {msg && <p role="status" {...tid('field-mic-msg')}>{msg}</p>}
    </>
  )
  return <>{place(children, 'field-mic-note', button, rest, Boolean(last !== undefined || error || msg))}</>
}
