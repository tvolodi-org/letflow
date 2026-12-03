/** T-3669: audio client and total draft parser, retained from T-3563. */
import { client } from '@/api/client'
export interface VoicePlace { id: string; code: string; name: string }
export interface VoiceItem extends VoicePlace { baseUnit: string }
export interface VoiceDraft { kind: string; items: VoiceItem[]; location: VoicePlace | null; toLocation: VoicePlace | null; quantity: string | null; transcript: string; notice?: string; lineStatus?: string }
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
/** T-3630: the status of the ONE line an «add a line» phrase asks for (`lines_version` 1); undefined = the old shape. */
const lineStatus = (lines: unknown): string | undefined => {
  const first = Array.isArray(lines) ? (lines[0] as Record<string, unknown> | undefined) : undefined
  return typeof first?.['status'] === 'string' ? first['status'] : undefined
}
export function parseVoiceDraft(body: unknown): VoiceDraft {
  const b = body as Record<string, unknown> | null
  if (typeof b !== 'object' || b === null || typeof b['kind'] !== 'string' || !Array.isArray(b['items'])) throw new VoiceAnswerError()
  const quantity = b['quantity']
  if (quantity != null && typeof quantity !== 'string') throw new VoiceAnswerError()
  return {
    kind: b['kind'], items: b['items'].map(item),
    location: place(b['location']), toLocation: place(b['to_location']),
    quantity: (quantity as string | null | undefined) ?? null,
    transcript: text(b['transcript']), notice: typeof b['notice'] === 'string' ? b['notice'] : undefined,
    lineStatus: lineStatus(b['lines']),
  }
}
/** The audio goes as `voice.webm` or `voice.m4a`, chosen from the recorded type (as the PWA does). */
export async function postVoiceAudio(audio: Blob, lang: VoiceLang, signal?: AbortSignal, kind?: string): Promise<VoiceDraft> {
  const form = new FormData()
  form.append('audio', audio, audio.type.includes('mp4') ? 'voice.m4a' : 'voice.webm')
  form.append('lang', lang)
  if (kind) form.append('kind', kind)
  return parseVoiceDraft(await client.post<unknown>(`${BASE}/draft`, form, signal))
}
export async function postVoiceText(phrase: string, lang: VoiceLang, signal?: AbortSignal, kind?: string): Promise<VoiceDraft> {
  return parseVoiceDraft(await client.post<unknown>(`${BASE}/draft-text`, kind ? { text: phrase, lang, kind } : { text: phrase, lang }, signal))
}
export type VoiceTarget = 'location' | 'item' | 'org_unit' | 'responsible' | 'supplier' | 'note'
export interface VoiceCandidate { id: string; code: string; name: string }
export interface VoiceTranscript { transcript: string; match: 'code' | 'name' | 'none'; candidates: VoiceCandidate[] }
/** T-3568: one phrase for one field; the server matches by code, then by name (no model call, nothing kept). */
export async function postVoiceTranscribe(audio: Blob, lang: VoiceLang, target: VoiceTarget, signal?: AbortSignal): Promise<VoiceTranscript> {
  const form = new FormData()
  form.append('audio', audio, audio.type.includes('mp4') ? 'voice.m4a' : 'voice.webm')
  form.append('lang', lang)
  form.append('target', target)
  const b = await client.post<Record<string, unknown>>(`${BASE}/transcribe`, form, signal)
  if (typeof b?.['transcript'] !== 'string' || !Array.isArray(b['candidates'])) throw new VoiceAnswerError()
  const match = b['match'] === 'code' || b['match'] === 'name' ? b['match'] : 'none'
  return { transcript: b['transcript'], match, candidates: b['candidates'].map((c) => {
    const r = c as Record<string, unknown>
    if (typeof r?.['id'] !== 'string') throw new VoiceAnswerError()
    return { id: r['id'], code: text(r['code']), name: text(r['name']) }
  }) }
}
/** The message id of a refusal (A3): speech off, audio too large or of another format, a provider that failed. */
export function voiceErrorId(error: unknown): string {
  const status = (error as { status?: number } | null)?.status
  const code = (error as { code?: string } | null)?.code
  if (status === 503 || code === 'speech_off') return 'err.off'
  if (status === 413) return 'err.large'
  if (status === 415) return 'err.format'
  if (status === 502 || status === 504) return 'err.provider'
  if (status === 403 || status === 404) return 'err.denied'
  return 'err.generic'
}
