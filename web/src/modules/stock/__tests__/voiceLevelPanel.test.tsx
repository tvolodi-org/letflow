// @vitest-environment jsdom
/** T-3564: level bar, auto-stop after a pause, hold and toggle modes, remembered settings (design A2, A9). */
import { afterEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { act, cleanup, fireEvent, render, screen } from '@testing-library/react'
import { IntlProvider } from 'react-intl'
import { emptyForm } from '../documents/documentsModel'
import { VoicePanel } from '../voice/VoicePanel'
import { voiceRu } from '../voice/voiceStrings'
import { createPauseDetector, frameDb, loadVoiceSettings } from '../voice/voiceLevel'

expect.extend(jestDomMatchers)
const clientMock = vi.hoisted(() => ({ post: vi.fn() }))
const fake = vi.hoisted(() => ({ start: vi.fn(), permission: vi.fn() }))
vi.mock('../voice/recorder', async (original) => ({ ...await original<object>(), startRecording: fake.start, queryMicPermission: fake.permission }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))
afterEach(() => { cleanup(); vi.useRealTimers(); vi.resetAllMocks(); localStorage.clear() })

const view = () => <IntlProvider locale="ru" messages={voiceRu}><VoicePanel kind="receipt" form={emptyForm('receipt')} onForm={() => {}} catalog={{ baseUomId: () => undefined }} /></IntlProvider>
const id = (x: string) => screen.getByTestId(`voice-${x}`)
function setup() {
  const r = { stop: vi.fn().mockResolvedValue(new Blob(['v'])), cancel: vi.fn() }
  let level: (db: number) => void = () => {}
  fake.start.mockImplementation(async (_s: unknown, cb: (db: number) => void) => { level = cb; return r })
  fake.permission.mockResolvedValue('prompt'); clientMock.post.mockResolvedValue({ kind: 'receipt', items: [], quantity: null, transcript: 'x' })
  return { r, feed: (...dbs: number[]) => act(() => { dbs.forEach((d) => level(d)) }) }
}

describe('pause detector', () => {
  it('stops only after speech and a full quiet pause; the bar follows the floor', () => {
    const d = createPauseDetector(1000)
    expect(Array.from({ length: 30 }, () => d.push(-60)).some((x) => x.stop)).toBe(false) // silence alone never stops
    expect(d.push(-60).fill).toBe(0)
    d.push(-40); expect(d.push(-40)).toMatchObject({ heard: true, stop: false, fill: 0.5 })
    const quiet = Array.from({ length: 10 }, () => d.push(-60))
    expect(quiet.slice(0, 9).some((x) => x.stop)).toBe(false); expect(quiet[9]!.stop).toBe(true)
  })
  it('a pause is the setting, and a loud sample restarts it', () => {
    const d = createPauseDetector(1500)
    d.push(-60); d.push(-40); d.push(-40)
    for (let i = 0; i < 14; i++) d.push(-60)
    d.push(-40); expect(Array.from({ length: 14 }, () => d.push(-60)).some((x) => x.stop)).toBe(false)
    expect(d.push(-60).stop).toBe(true)
  })
  it('frameDb reads silence as -100 and full scale as about 0', () => {
    expect(frameDb(new Uint8Array(8).fill(128))).toBe(-100)
    expect(frameDb(new Uint8Array(8).fill(255))).toBeGreaterThan(-1)
  })
})

describe('voice panel modes', () => {
  it('toggle: the level bar shows while listening and a pause sends; Stop stays', async () => {
    const { r, feed } = setup(); render(view())
    fireEvent.click(id('speak')); await act(async () => {})
    expect(id('level')).toBeInTheDocument(); expect(id('stop')).toBeInTheDocument()
    await feed(-60, -40, -40); expect(id('level')).toHaveAttribute('value', '0.5')
    await feed(...Array(15).fill(-60)); await act(async () => {})
    expect(r.stop).toHaveBeenCalledTimes(1); expect(clientMock.post).toHaveBeenCalledTimes(1)
    expect(screen.queryByTestId('voice-level')).not.toBeInTheDocument()
  })
  it('toggle: silence alone never sends, and after 8 s the panel says it hears nothing', async () => {
    vi.useFakeTimers(); const { r, feed } = setup(); render(view())
    fireEvent.click(id('speak')); await act(async () => {})
    await feed(...Array(30).fill(-60)); expect(r.stop).not.toHaveBeenCalled()
    await act(async () => { vi.advanceTimersByTime(8_000) })
    expect(id('status')).toHaveTextContent(voiceRu['stock.voice.hearNothing']!)
  })
  it('the mode and the pause are remembered; hold has no auto-stop', async () => {
    setup(); const first = render(view())
    fireEvent.click(id('options')); fireEvent.click(id('pause-2000')); fireEvent.click(id('mode-hold'))
    expect(loadVoiceSettings()).toEqual({ mode: 'hold', pauseMs: 2000, windowMs: 6000 })
    first.unmount(); render(view()); fireEvent.click(id('options'))
    expect(id('mode-hold')).toHaveAttribute('aria-pressed', 'true'); expect(id('speak')).toHaveTextContent(voiceRu['stock.voice.holdToSpeak']!)
    expect(screen.queryByTestId('voice-pause-1500')).not.toBeInTheDocument()
  })
  it('hold: release sends; a short press sends nothing and says to hold; a lost touch cancels', async () => {
    localStorage.setItem('letflow.voice_mode', 'hold'); const { r, feed } = setup(); render(view())
    vi.useFakeTimers({ toFake: ['Date'] })
    const press = () => fireEvent.pointerDown(id('speak'))
    press(); await act(async () => {}); await feed(-60, -40, -40, ...Array(30).fill(-60))
    expect(r.stop).not.toHaveBeenCalled(); vi.setSystemTime(Date.now() + 1000)
    fireEvent.pointerUp(id('speak')); await act(async () => {}); expect(r.stop).toHaveBeenCalledTimes(1)
    await act(async () => {}); const second = setup()
    press(); await act(async () => {}); fireEvent.pointerUp(id('speak')); await act(async () => {})
    expect(second.r.cancel).toHaveBeenCalled(); expect(id('status')).toHaveTextContent(voiceRu['stock.voice.hold.hint']!)
    const third = setup(); press(); await act(async () => {}); vi.setSystemTime(Date.now() + 1000)
    fireEvent.pointerCancel(id('speak')); expect(third.r.cancel).toHaveBeenCalled(); expect(third.r.stop).not.toHaveBeenCalled()
  })
})
