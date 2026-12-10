/** T-3564 (web voice part 4): the level of the microphone and the pause that ends a phrase (design A2, A9; first-use
 *  design section 3). No fixed threshold: speech is a rise above the quietest level seen so far (the floor). */
export const SAMPLE_MS = 100
export const PAUSES_MS = [1000, 1500, 2000, 3000] as const
export const WINDOWS_MS = [3000, 6000, 10000] as const
export type VoiceMode = 'toggle' | 'hold'
export const DEFAULT_PAUSE_MS = 1500
const MODE_KEY = 'letflow.voice_mode'
const PAUSE_KEY = 'letflow.voice_pause_ms'
const WINDOW_KEY = 'letflow.voice_post_window_ms'
const SPEECH_RISE_DB = 15, QUIET_RISE_DB = 8, BAR_RANGE_DB = 40, SILENT_DB = -100

export function loadVoiceSettings(): { mode: VoiceMode; pauseMs: number; windowMs: number } {
  try {
    const mode = localStorage.getItem(MODE_KEY) === 'hold' ? 'hold' : 'toggle'
    const pause = Number(localStorage.getItem(PAUSE_KEY))
    const win = Number(localStorage.getItem(WINDOW_KEY))
    return { mode, pauseMs: (PAUSES_MS as readonly number[]).includes(pause) ? pause : DEFAULT_PAUSE_MS, windowMs: (WINDOWS_MS as readonly number[]).includes(win) ? win : 6000 }
  } catch { return { mode: 'toggle', pauseMs: DEFAULT_PAUSE_MS, windowMs: 6000 } }
}
export function saveVoiceSetting(key: 'mode' | 'pause' | 'window', value: string | number) {
  try { localStorage.setItem(key === 'mode' ? MODE_KEY : key === 'window' ? WINDOW_KEY : PAUSE_KEY, String(value)) } catch { /* preference only */ }
}

/** One call per sample (dB). `fill` is the bar (0..1); `stop` is true once speech was heard and the pause has passed. */
export function createPauseDetector(pauseMs: number) {
  const quietNeeded = Math.max(1, Math.round(pauseMs / SAMPLE_MS))
  let floor = Infinity, loud = 0, quiet = 0, heard = false
  return {
    push(db: number) {
      if (db > SILENT_DB && db < floor) floor = db
      const base = Number.isFinite(floor) ? floor : db
      loud = db >= base + SPEECH_RISE_DB ? loud + 1 : 0
      if (loud >= 2) heard = true
      quiet = heard && (db <= SILENT_DB || db < base + QUIET_RISE_DB) ? quiet + 1 : 0
      return { fill: Math.min(1, Math.max(0, (db - base) / BAR_RANGE_DB)), heard, stop: heard && quiet >= quietNeeded }
    },
  }
}

/** RMS of a time-domain frame in dB (-100 for silence). */
export function frameDb(frame: Uint8Array): number {
  let sum = 0
  for (const v of frame) sum += ((v - 128) / 128) ** 2
  const rms = Math.sqrt(sum / (frame.length || 1))
  return rms > 0 ? Math.max(SILENT_DB, 20 * Math.log10(rms)) : SILENT_DB
}
