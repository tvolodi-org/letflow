/** recorder — T-3561 (web voice part 1): the microphone of a browser tab. Audio stays in memory and every track is
 *  stopped after stop, cancel, error and abort. The page needs https and must not send `Permissions-Policy:
 *  microphone=()`; on 2026-12-01 qa.bizdala.com sent no such header, so the browser's question can open there. */

/** In the order of preference: Opus in WebM (Chrome, Edge, Firefox), AAC in MP4 (Safari). The server refuses Ogg. */
const AUDIO_TYPES = ['audio/webm;codecs=opus', 'audio/webm', 'audio/mp4']

/** `dismissed`: the question was closed without an answer, so it can be asked again (not a refusal). */
export type MicProblem = 'insecure' | 'unsupported' | 'denied' | 'dismissed' | 'unavailable'

export class MicError extends Error {
  constructor(readonly problem: MicProblem) {
    super(`microphone: ${problem}`)
    this.name = 'MicError'
  }
}

export interface Recording {
  /** Ends the recording and resolves with the audio. Rejects with a MicError when the recorder failed. */
  stop(): Promise<Blob>
  /** Ends the recording and drops the audio. */
  cancel(): void
}

export function chooseAudioType(): string | null {
  if (typeof MediaRecorder === 'undefined') return null
  return AUDIO_TYPES.find((type) => MediaRecorder.isTypeSupported(type)) ?? null
}

/** The microphone permission of this site, or null when the browser cannot be asked (the panel then shows Ready). */
export async function queryMicPermission(): Promise<PermissionState | null> {
  try {
    return (await navigator.permissions.query({ name: 'microphone' as PermissionName })).state
  } catch {
    return null
  }
}

async function micProblem(error: unknown): Promise<MicProblem> {
  const name = (error as { name?: unknown } | null)?.name
  if (name === 'SecurityError') return 'denied'
  if (name !== 'NotAllowedError') return 'unavailable'
  return (await queryMicPermission()) === 'prompt' ? 'dismissed' : 'denied'
}

/** Asks for the microphone and starts to record: call it after a tap only. `signal` gives up a start that is still
 *  waiting for the user's answer (the form closed); a running recording is ended with `cancel()`. */
export async function startRecording(signal?: AbortSignal): Promise<Recording> {
  if (!navigator.mediaDevices?.getUserMedia) {
    throw new MicError(window.isSecureContext === false ? 'insecure' : 'unsupported')
  }
  const mimeType = chooseAudioType()
  if (!mimeType) throw new MicError('unsupported')
  let stream: MediaStream
  try {
    stream = await navigator.mediaDevices.getUserMedia({ audio: true })
  } catch (error) {
    throw new MicError(await micProblem(error))
  }
  const release = () => stream.getTracks().forEach((track) => track.stop())
  try {
    signal?.throwIfAborted()
    const recorder = new MediaRecorder(stream, { mimeType })
    const chunks: Blob[] = []
    const audio = new Promise<Blob>((resolve, reject) => {
      recorder.ondataavailable = (event) => chunks.push(event.data)
      recorder.onstop = () => {
        release()
        resolve(new Blob(chunks, { type: mimeType }))
      }
      recorder.onerror = () => {
        release()
        reject(new MicError('unavailable'))
      }
    })
    audio.catch(() => {}) // a failure before stop() is delivered by stop()
    recorder.start()
    const end = () => {
      if (recorder.state !== 'inactive') recorder.stop()
      release()
    }
    return {
      stop: () => {
        end()
        return audio
      },
      cancel: () => {
        recorder.ondataavailable = null
        chunks.length = 0
        end()
      },
    }
  } catch (error) {
    release()
    if (signal?.aborted) throw error
    throw new MicError('unavailable')
  }
}
