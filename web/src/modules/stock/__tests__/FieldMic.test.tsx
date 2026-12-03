// @vitest-environment jsdom
/** T-3568: the field microphones: select by one exact code, numbered buttons, nothing found, and the note that is added to. */
import { useState } from 'react'
import { afterEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { act, cleanup, fireEvent, render, screen } from '@testing-library/react'
import { IntlProvider } from 'react-intl'
import { FieldMic, NoteMic, spokenNumber } from '../voice/FieldMic'
import { voiceRu } from '../voice/voiceStrings'

expect.extend(jestDomMatchers)
const clientMock = vi.hoisted(() => ({ post: vi.fn() }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))
const rec = vi.hoisted(() => ({ start: vi.fn() }))
vi.mock('../voice/recorder', async (importOriginal) => ({ ...(await importOriginal<object>()), startRecording: rec.start }))
afterEach(() => { cleanup(); vi.resetAllMocks() })

const cand = (id: string, code: string, name: string) => ({ id, code, name, score: 1 })
const say = async (testId: string, answer: object) => {
  rec.start.mockResolvedValue({ stop: vi.fn().mockResolvedValue(new Blob(['v'], { type: 'audio/webm' })), cancel: vi.fn() })
  clientMock.post.mockResolvedValue({ transcript: 'x', match: 'none', candidates: [], ...answer })
  fireEvent.click(screen.getByTestId(testId)); await act(async () => {})
  fireEvent.click(screen.getByTestId(testId)); await act(async () => {})
}
const options = [{ value: 'l1', label: 'R2' }, { value: 'l2', label: 'R3' }]
let picked: string[] = []
const renderField = () => render(<IntlProvider locale="ru" messages={voiceRu}><FieldMic target="location" options={options} onPick={(id) => picked.push(id)} /></IntlProvider>)

describe('field microphone', () => {
  it('sends the target and selects by itself on one exact code', async () => {
    picked = []; renderField()
    await say('field-mic-location-btn', { transcript: 'ар два', match: 'code', candidates: [cand('l1', 'R2', 'Right 2')] })
    expect(clientMock.post.mock.calls[0]![0]).toMatch(/\/voice\/transcribe$/)
    expect((clientMock.post.mock.calls[0]![1] as FormData).get('target')).toBe('location')
    expect(picked).toEqual(['l1'])
    expect(screen.getByTestId('field-mic-msg')).toHaveTextContent('R2 Right 2')
  })
  it('several candidates give numbered buttons; nothing is selected until one is tapped', async () => {
    picked = []; renderField()
    await say('field-mic-location-btn', { match: 'name', candidates: [cand('l1', 'R2', 'A'), cand('l2', 'R3', 'B')] })
    expect(picked).toEqual([])
    fireEvent.click(screen.getByRole('button', { name: /^2\. R3/ }))
    expect(picked).toEqual(['l2'])
  })
  it('a spoken number picks the shown candidate', async () => {
    picked = []; renderField()
    await say('field-mic-location-btn', { match: 'name', candidates: [cand('l1', 'R2', 'A'), cand('l2', 'R3', 'B')] })
    await say('field-mic-location-btn', { transcript: 'два' })
    expect(picked).toEqual(['l2'])
    expect(spokenNumber('Пять.')).toBe(5)
    expect(spokenNumber('склад')).toBeNull()
  })
  it('nothing found says what was heard and picks nothing', async () => {
    picked = []; renderField()
    await say('field-mic-location-btn', { transcript: 'ничего' })
    expect(picked).toEqual([])
    expect(screen.getByTestId('field-mic-msg')).toHaveTextContent('Я услышал: ничего.')
  })
  it('a code that is not in the options of the form is left to the user', async () => {
    picked = []; renderField()
    await say('field-mic-location-btn', { match: 'code', candidates: [cand('zz', 'Q1', 'Q')] })
    expect(picked).toEqual([])
    expect(screen.getByTestId('field-mic-msg')).toHaveTextContent('Нет в списке')
  })
})

describe('note microphone', () => {
  function Note({ start, max = 500 }: { start: string; max?: number }) {
    const [v, setV] = useState(start)
    return <IntlProvider locale="ru" messages={voiceRu}><NoteMic value={v} max={max} onChange={setV} /><output {...{ ['data-testid']: 'note' }}>{v}</output></IntlProvider>
  }
  it('adds after the existing text, undo removes the last piece, a command word stays text', async () => {
    render(<Note start="первое" />)
    await say('field-mic-note-btn', { transcript: 'проведи документ' })
    expect(clientMock.post.mock.calls[0]![0]).toMatch(/\/voice\/transcribe$/)
    expect(screen.getByTestId('note')).toHaveTextContent('первое проведи документ')
    fireEvent.click(screen.getByTestId('field-mic-note-undo'))
    expect(screen.getByTestId('note')).toHaveTextContent(/^первое$/)
  })
  it('text over the limit is not added and the panel says so', async () => {
    render(<Note start="abc" max={10} />)
    await say('field-mic-note-btn', { transcript: 'очень длинная фраза' })
    expect(screen.getByTestId('note')).toHaveTextContent(/^abc$/)
    expect(screen.getByTestId('field-mic-msg')).toHaveTextContent('длиннее 10')
  })
})
