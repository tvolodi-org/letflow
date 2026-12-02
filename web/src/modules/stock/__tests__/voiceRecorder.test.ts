// @vitest-environment jsdom
/** T-3561: the web voice recorder (a fake MediaRecorder and microphone). */
import { afterEach, describe, expect, it, vi } from 'vitest'
import { chooseAudioType, queryMicPermission, startRecording } from '../voice/recorder'

const stopTrack = vi.fn()
const stream = { getTracks: () => [{ stop: stopTrack }] }

class FakeRecorder {
  static types: string[] = []
  static last: FakeRecorder
  static isTypeSupported = (type: string) => FakeRecorder.types.includes(type)
  state = 'inactive'
  ondataavailable?: (e: { data: Blob }) => void
  onstop?: () => void
  onerror?: () => void
  constructor(_stream: unknown, readonly options: { mimeType: string }) { FakeRecorder.last = this }
  start() { this.state = 'recording' }
  static silent = false // a browser that loses the stop event
  stop() {
    this.state = 'inactive'
    if (FakeRecorder.silent) return
    this.ondataavailable?.({ data: new Blob(['abc']) })
    this.onstop?.()
  }
}

function browser({ types = ['audio/webm'], getUserMedia = vi.fn().mockResolvedValue(stream), permission = 'prompt' } = {}) {
  FakeRecorder.types = types
  vi.stubGlobal('MediaRecorder', FakeRecorder)
  vi.stubGlobal('navigator', { mediaDevices: { getUserMedia }, permissions: { query: vi.fn().mockResolvedValue({ state: permission }) } })
  return getUserMedia
}

afterEach(() => { vi.unstubAllGlobals(); vi.useRealTimers(); stopTrack.mockClear(); FakeRecorder.silent = false })

describe('web voice recorder', () => {
  it.each([
    [['audio/mp4', 'audio/webm', 'audio/webm;codecs=opus'], 'audio/webm;codecs=opus'],
    [['audio/mp4', 'audio/webm'], 'audio/webm'],
    [['audio/mp4'], 'audio/mp4'],
    [['audio/ogg'], null],
  ])('from %j records %s, never Ogg', (types, chosen) => {
    browser({ types })
    expect(chooseAudioType()).toBe(chosen)
  })

  it('records after the call only; stop gives the audio and stops the track', async () => {
    const getUserMedia = browser({ types: ['audio/mp4'] })
    expect(getUserMedia).not.toHaveBeenCalled()
    const recording = await startRecording()
    expect(getUserMedia).toHaveBeenCalledWith({ audio: true })
    expect(FakeRecorder.last.options).toEqual({ mimeType: 'audio/mp4' })
    const audio = await recording.stop()
    expect([audio.size, audio.type]).toEqual([3, 'audio/mp4'])
    expect(stopTrack).toHaveBeenCalled()
  })

  it('stops the track on cancel and on a recorder error; an aborted start does not ask', async () => {
    browser()
    ;(await startRecording()).cancel()
    expect(stopTrack).toHaveBeenCalled()
    stopTrack.mockClear()
    const failing = await startRecording()
    FakeRecorder.last.onerror?.()
    expect(stopTrack).toHaveBeenCalled()
    await expect(failing.stop()).rejects.toMatchObject({ problem: 'unavailable' })
    const getUserMedia = browser()
    await expect(startRecording(AbortSignal.abort())).rejects.toMatchObject({ name: 'AbortError' })
    expect(getUserMedia).not.toHaveBeenCalled()
  })

  it.each(['allowed', 'refused'])('aborted while the question is open, then %s: AbortError, no open track', async (answer) => {
    const form = new AbortController()
    const question = vi.fn(async () => {
      form.abort() // the form closes before the answer
      if (answer === 'refused') throw new DOMException('x', 'NotAllowedError')
      return stream
    })
    browser({ getUserMedia: question })
    const start = startRecording(form.signal)
    await expect(start).rejects.toMatchObject({ name: 'AbortError' })
    expect(stopTrack).toHaveBeenCalledTimes(answer === 'allowed' ? 1 : 0)
  })

  it('an abort after the start stops the recorder and the track', async () => {
    browser()
    const form = new AbortController()
    await startRecording(form.signal)
    form.abort()
    expect(FakeRecorder.last.state).toBe('inactive')
    expect(stopTrack).toHaveBeenCalled()
  })

  it('stops the track when the recorder cannot start, and when the stop event never comes', async () => {
    browser()
    vi.spyOn(FakeRecorder.prototype, 'start').mockImplementationOnce(() => { throw new Error('x') })
    await expect(startRecording()).rejects.toMatchObject({ problem: 'unavailable' })
    expect(stopTrack).toHaveBeenCalled()
    stopTrack.mockClear()
    vi.useFakeTimers()
    FakeRecorder.silent = true
    const recording = await startRecording()
    const lost = expect(recording.stop()).rejects.toMatchObject({ problem: 'unavailable' })
    expect(stopTrack).toHaveBeenCalled()
    await vi.advanceTimersByTimeAsync(5000)
    await lost
  })

  it.each([
    ['NotAllowedError', 'denied', 'denied'],
    ['NotAllowedError', 'prompt', 'dismissed'],
    ['SecurityError', 'prompt', 'denied'],
    ['NotFoundError', 'granted', 'unavailable'],
  ])('%s with permission %s is %s', async (name, permission, problem) => {
    browser({ permission, getUserMedia: vi.fn().mockRejectedValue(new DOMException('x', name)) })
    await expect(startRecording()).rejects.toMatchObject({ problem })
  })

  it('tells an insecure page and a browser that cannot record apart, without asking', async () => {
    const getUserMedia = browser({ types: [] })
    await expect(startRecording()).rejects.toMatchObject({ problem: 'unsupported' })
    expect(getUserMedia).not.toHaveBeenCalled()
    vi.stubGlobal('navigator', {})
    vi.stubGlobal('isSecureContext', false)
    await expect(startRecording()).rejects.toMatchObject({ problem: 'insecure' })
  })

  it('reads the permission; null when the browser cannot be asked', async () => {
    browser({ permission: 'granted' })
    expect(await queryMicPermission()).toBe('granted')
    vi.stubGlobal('navigator', { permissions: { query: vi.fn().mockRejectedValue(new TypeError()) } })
    expect(await queryMicPermission()).toBeNull()
  })
})
