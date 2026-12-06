/** T-3584 (POST BY VOICE, web, D-232/D-234; design sr8 A13): the confirmation dialogue. The SERVER holds the one-time token and
 *  builds the summary from the stored document; here only the exact confirmation word (heard by the server) or the big
 *  button continues, anything else cancels. Reading: microphone closed. Training (`practice`): nothing is sent. */
import { useCallback, useEffect, useRef, useState } from 'react'
import { useIntl } from 'react-intl'
import { Dialog } from '@/components/ui/Dialog'
import { startRecording, type Recording } from './recorder'
import { createPauseDetector } from './voiceLevel'
import { postVoiceConfirm, postVoiceIntent, type VoiceLang } from './voice.api'

type Phase = 'checking' | 'reading' | 'listening' | 'sending' | 'done' | 'cancelled' | 'failed'
export interface PostVoiceProps {
  lang: VoiceLang
  /** The audio of the post command (the server hears it again); null in training. */
  audio: Blob | null
  /** Saves the open document by the normal path, answers its id or null when the save was refused. */
  saveFirst: () => Promise<string | null>
  /** TRAINING: this text is read and confirmed, nothing is saved or sent. */
  practice?: string
  /** No speech within this window = cancel (setting 3-10 s, default 6 s). */
  windowMs?: number
  pauseMs?: number
  /** `done` = the dialogue ended with the document issued or posted (a cancel or a refusal is false). */
  onClose: (done: boolean) => void
}

/** The browser's voice for the phrase language; none = the screen only. Kazakh is never read with a Russian voice. */
export function readAloud(text: string, lang: VoiceLang): Promise<boolean> {
  const synth = typeof window === 'undefined' ? undefined : window.speechSynthesis
  if (!synth || typeof SpeechSynthesisUtterance === 'undefined') return Promise.resolve(false)
  const voice = synth.getVoices().find((v) => v.lang.toLowerCase().startsWith(lang))
  if (!voice) return Promise.resolve(false)
  return new Promise((resolve) => {
    const u = new SpeechSynthesisUtterance(text)
    u.voice = voice; u.lang = voice.lang
    // The end event can fail (iPhone): a timer ends the reading too.
    const timer = window.setTimeout(() => resolve(true), 3000 + text.length * 120)
    const done = (ok: boolean) => { window.clearTimeout(timer); resolve(ok) }
    u.onend = () => done(true); u.onerror = () => done(false)
    synth.cancel(); synth.speak(u)
  })
}

/** The server's problem body carries the refusal reason as `reason` (the client keeps the body in `details`). */
const refusal = (e: unknown): [string, string | null] => {
  const x = e as { status?: number; details?: { reason?: unknown } } | null
  if (x?.status === 403) return ['forbidden', null]
  const why = typeof x?.details?.reason === 'string' ? x.details.reason : null
  return x?.status === 422 && why === 'voice_post_off' ? ['off', null] : ['failed', why]
}

export function PostVoiceDialog({ lang, audio, saveFirst, practice, windowMs = 6000, pauseMs = 1500, onClose }: PostVoiceProps) {
  const intl = useIntl()
  const t = (id: string) => intl.formatMessage({ id: `stock.voice.post.${id}` })
  /** The server sends a reason CODE: shown in words when the catalogue knows it, else as the code. */
  const word = lang === 'kk' ? 'Растаймын' : 'Подтверждаю' // the phrase language's word, not the UI language's
  const reasonText = (code: string) => (intl.messages[`stock.voice.post.reason.${code}`] ? t(`reason.${code}`) : code)
  const [phase, setPhase] = useState<Phase>('checking')
  const [msg, setMsg] = useState('checking')
  const [summary, setSummary] = useState('')
  const [noVoice, setNoVoice] = useState(false)
  const [reason, setReason] = useState<string | null>(null)
  const ctx = useRef<{ id: string | null; token: string | null; phase: Phase; dead: boolean; rec: Recording | null; timer: number }>(
    { id: null, token: null, phase: 'checking', dead: false, rec: null, timer: 0 })
  const go = useCallback((p: Phase, m: string, why: string | null = null) => {
    if (ctx.current.dead) return
    ctx.current.phase = p; setPhase(p); setMsg(m); setReason(why)
  }, [])
  const unlisten = useCallback(() => { window.clearTimeout(ctx.current.timer); ctx.current.rec?.cancel(); ctx.current.rec = null }, [])
  const end = useCallback((p: Phase, m: string, why: string | null = null) => { unlisten(); ctx.current.token = null; go(p, m, why) }, [go, unlisten])

  const confirm = useCallback(async (spoken?: Blob) => {
    const c = ctx.current
    if (c.phase !== 'reading' && c.phase !== 'listening') return
    unlisten()
    go('sending', 'sending')
    if (practice !== undefined) return end('done', 'practiceDone')
    for (let attempt = 0; attempt < 2; attempt++) {
      try {
        const r = await postVoiceConfirm(c.id!, c.token!, lang, spoken)
        if (r.outcome === 'posted') return end('done', 'posted')
        if (r.outcome === 'issued_not_posted') return end('done', 'issuedNotPosted', r.reason)
        return end('cancelled', r.outcome, r.reason)
      } catch (e) {
        // A lost answer: ask again once with the same token (the server returns the FIRST outcome); never assume.
        const status = (e as { status?: number } | null)?.status
        if (typeof status === 'number' && status >= 400 && status < 500) return end('failed', ...refusal(e))
      }
    }
    end('failed', 'unknown')
  }, [lang, practice, go, end, unlisten])

  const listen = useCallback(async () => {
    const c = ctx.current
    const detector = createPauseDetector(pauseMs)
    let heard = false
    const finish = async () => {
      const r = c.rec
      if (c.phase !== 'listening' || !r) return
      c.rec = null; window.clearTimeout(c.timer)
      if (!heard) { r.cancel(); return end('cancelled', 'nothing') }
      try { await confirm(await r.stop()) } catch { end('cancelled', 'nothing') }
    }
    try {
      const r = await startRecording(undefined, (db) => {
        const s = detector.push(db)
        if (s.heard && !heard) { heard = true; window.clearTimeout(c.timer); c.timer = window.setTimeout(() => void finish(), 15_000) } // first speech: the pause ends the phrase, 15 s cap
        if (s.stop) void finish()
      })
      if (c.dead || c.phase !== 'reading') { r.cancel(); return }
      c.rec = r; go('listening', 'listening')
      c.timer = window.setTimeout(() => void finish(), windowMs)
    } catch { go('reading', 'buttons') } // no microphone: the big buttons are the way
  }, [confirm, go, end, pauseMs, windowMs])

  useEffect(() => {
    const c = ctx.current
    c.dead = false
    void (async () => {
      let text = practice ?? ''
      if (practice === undefined) {
        const id = await saveFirst()
        if (c.dead) return
        if (id === null || audio === null) return end('failed', 'save')
        c.id = id
        try {
          const intent = await postVoiceIntent(id, audio, lang)
          if (c.dead) return
          c.token = intent.token; text = intent.spoken
        } catch (e) { return end('failed', ...refusal(e)) }
      }
      setSummary(text)
      go('reading', 'reading')
      const read = await readAloud(text, lang)
      if (c.dead || c.phase !== 'reading') return
      setNoVoice(!read)
      await new Promise((r) => window.setTimeout(r, 300))
      if (!c.dead && c.phase === 'reading') void listen()
    })()
    return () => { c.dead = true; unlisten(); window.speechSynthesis?.cancel() }
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [])

  const open = phase === 'reading' || phase === 'listening'
  const cancel = () => {
    if (phase === 'sending') return
    if (open) return end('cancelled', 'cancelled')
    onClose(phase === 'done')
  }
  return (
    <Dialog open size="l" bigButtons title={t('title')} confirmText={open ? t('confirm') : t('close')} cancelText={t('cancel')}
      onConfirm={() => (open ? void confirm() : onClose(phase === 'done'))} onCancel={cancel} isLoading={phase === 'checking' || phase === 'sending'}
      testId="post-voice-dialog">
      {summary && <p data-testid="post-voice-summary">{summary}</p>}
      <p role="status" aria-live="assertive" data-testid="post-voice-status">{t(msg)}{reason ? `: ${reasonText(reason)}` : ''}</p>
      {open && <p>{intl.formatMessage({ id: `stock.voice.post.${phase === 'listening' ? 'listening' : 'say'}` }, { word })}</p>}
      {noVoice && <p data-testid="post-voice-novoice">{t('noVoice')}</p>}
      {practice !== undefined && <p>{t('practice')}</p>}
    </Dialog>
  )
}
