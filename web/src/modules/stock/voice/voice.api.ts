/** voice.api — T-3563 (docs/sr8-web-form-voice.md A3, A4): the two read-only voice routes of the stock module and a
 *  total parser of their answer. Nothing is stored by the server. */
import { client } from '@/api/client'
import type { VoiceDraft, VoiceItem, VoicePlace } from './applyVoiceDraft'

const BASE = '/api/v1/modules/stock/voice'
export type VoiceLang = 'ru' | 'kk'

export class VoiceAnswerError extends Error {}

const text = (v: unknown): string => (typeof v === 'string' ? v : '')
const place = (raw: unknown): VoicePlace | null => {
  if (raw == null) return null
  const r = raw as Record<string, unknown>
  if (typeof raw !== 'object' || typeof r['id'] !== 'string') throw new VoiceAnswerError()
  return { id: r['id'], code: text(r['code']), name: text(r['name']) }
}
const item = (raw: unknown): VoiceItem => {
  const r = raw as Record<string, unknown>
  if (typeof raw !== 'object' || raw === null || typeof r['id'] !== 'string') throw new VoiceAnswerError()
  return { id: r['id'], code: text(r['code']), name: text(r['name']), baseUnit: text(r['base_unit']) }
}

export function parseVoiceDraft(body: unknown): VoiceDraft {
  const b = body as Record<string, unknown> | null
  if (typeof b !== 'object' || b === null || typeof b['kind'] !== 'string' || !Array.isArray(b['items'])) throw new VoiceAnswerError()
  const quantity = b['quantity']
  if (quantity != null && typeof quantity !== 'string') throw new VoiceAnswerError()
  return {
    kind: b['kind'],
    items: b['items'].map(item),
    location: place(b['location']),
    toLocation: place(b['to_location']),
    quantity: (quantity as string | null | undefined) ?? null,
    transcript: text(b['transcript']),
    notice: typeof b['notice'] === 'string' ? b['notice'] : undefined,
  }
}

/** The audio goes as `voice.webm` or `voice.m4a`, chosen from the recorded type (as the PWA does). */
export async function postVoiceAudio(audio: Blob, lang: VoiceLang, signal?: AbortSignal): Promise<VoiceDraft> {
  const form = new FormData()
  form.append('audio', audio, audio.type.includes('mp4') ? 'voice.m4a' : 'voice.webm')
  form.append('lang', lang)
  return parseVoiceDraft(await client.post<unknown>(`${BASE}/draft`, form, signal))
}

export async function postVoiceText(phrase: string, lang: VoiceLang, signal?: AbortSignal): Promise<VoiceDraft> {
  return parseVoiceDraft(await client.post<unknown>(`${BASE}/draft-text`, { text: phrase, lang }, signal))
}

/** The message id of a refusal (A3): speech off, audio too large or of another format, a provider that failed. */
export function voiceErrorId(error: unknown): string {
  const status = (error as { status?: number } | null)?.status
  const code = (error as { code?: string } | null)?.code
  if (status === 503 || code === 'speech_off') return 'stock.voice.err.off'
  if (status === 413) return 'stock.voice.err.large'
  if (status === 415) return 'stock.voice.err.format'
  if (status === 502 || status === 504) return 'stock.voice.err.provider'
  if (status === 403 || status === 404) return 'stock.voice.err.denied'
  return 'stock.voice.err.generic'
}
