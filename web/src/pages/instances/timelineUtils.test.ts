import { describe, expect, it } from 'vitest'
import {
  getTimelineActorDisplayName,
  getTimelineDetail,
  getTimelineSecondaryContext,
  isSystemActor,
  mergeTimelineItems,
} from './timelineUtils'
import type { TimelineEntry } from '@/types/api'

function makeEntry(overrides: Partial<TimelineEntry> = {}): TimelineEntry {
  return {
    event_type: 'TASK_COMPLETED',
    timestamp: '2026-05-25T11:20:40Z',
    actor_display_name: 'Alice Kim',
    description: 'Task review completed by Alice Kim',
    instance_id: 'd5a8b7c6-5a9c-4d95-b2cf-706b9395666f',
    event_id: '7ccf1f98-0cb5-4df4-a9dc-fd57e7d53ac3',
    sequence_num: 88,
    task_id: '759b66fe-e6c6-47d4-af61-97d5e5ccfe6a',
    node_id: 'task_review',
    metadata: {},
    ...overrides,
  }
}

describe('timelineUtils', () => {
  it('falls back to system when actor display name is blank', () => {
    expect(getTimelineActorDisplayName('  ')).toBe('system')
    expect(getTimelineActorDisplayName(undefined)).toBe('system')
  })

  it('preserves non-empty actor display name', () => {
    expect(getTimelineActorDisplayName('  Jamie  ')).toBe('Jamie')
  })

  it('names the platform in the language of the screen when the server says "system"', () => {
    // The server sends the literal "system" (`Letflow.Instances.resolve_actor_display_name/3`
    // falls back to it when the event carries no actor): it is the platform's own word, so a ru or
    // a kk screen shows the word of the catalogue, not the English literal (T-5459).
    expect(getTimelineActorDisplayName('system', 'en')).toBe('system')
    expect(getTimelineActorDisplayName('system', 'ru')).toBe('система')
    expect(getTimelineActorDisplayName('system', 'kk')).toBe('жүйе')
    expect(getTimelineActorDisplayName('  system  ', 'ru')).toBe('система')
  })

  it('knows the actor that is the platform from the one that is a user', () => {
    expect(isSystemActor('system')).toBe(true)
    expect(isSystemActor('  ')).toBe(true)
    expect(isSystemActor(null)).toBe(true)
    expect(isSystemActor(undefined)).toBe(true)
    expect(isSystemActor('Анна Иванова')).toBe(false)
    // A name that only starts with the word of the server is a name, not the platform.
    expect(isSystemActor('system administrator')).toBe(false)
  })

  it('renders secondary context from node and task ids', () => {
    const entry = makeEntry()

    // The words come from the catalogue of the panels (T-5459): a node of the graph is a step of the
    // process, so the row says "Step" and not "Node".
    expect(getTimelineSecondaryContext(entry, 'en')).toBe(
      'Step task_review • Task 759b66fe-e6c6-47d4-af61-97d5e5ccfe6a',
    )
    expect(getTimelineSecondaryContext(entry, 'ru')).toBe(
      'Шаг task_review • Задача 759b66fe-e6c6-47d4-af61-97d5e5ccfe6a',
    )
    expect(getTimelineSecondaryContext(entry, 'kk')).toBe(
      'Қадам task_review • Тапсырма 759b66fe-e6c6-47d4-af61-97d5e5ccfe6a',
    )
  })

  it('renders node-only secondary context', () => {
    const entry = makeEntry({ task_id: null })
    expect(getTimelineSecondaryContext(entry, 'en')).toBe('Step task_review')
    expect(getTimelineSecondaryContext(entry, 'ru')).toBe('Шаг task_review')
    expect(getTimelineSecondaryContext(entry, 'kk')).toBe('Қадам task_review')
  })

  it('renders empty secondary context when node and task are missing', () => {
    const entry = makeEntry({ task_id: null, node_id: null })
    expect(getTimelineSecondaryContext(entry)).toBe('')
  })

  it('reads the fact of the event out of the sentence of the server (T-5459)', () => {
    // The word of the event is in the catalogue; the FACT the server's sentence carries is read
    // from the sentence itself, so the screen shows the name of the file in the language of the
    // screen and never the English sentence.
    const attached = makeEntry({
      event_type: 'ATTACHMENT_ATTACHED',
      description: 'delivery-note-hamburg-signed.pdf attached by Alice Kim',
    })
    expect(getTimelineDetail(attached, 'en')).toEqual({
      labelKey: 'instances.timeline.detail.file',
      value: 'delivery-note-hamburg-signed.pdf',
    })

    const removed = makeEntry({
      event_type: 'ATTACHMENT_REMOVED',
      description: 'delivery-note-hamburg-signed.pdf removed by Alice Kim',
    })
    expect(getTimelineDetail(removed, 'en')).toEqual({
      labelKey: 'instances.timeline.detail.file',
      value: 'delivery-note-hamburg-signed.pdf',
    })

    const error = makeEntry({
      event_type: 'EXECUTION_ERROR',
      description: 'Execution error (TIMEOUT) reported by Alice Kim',
    })
    expect(getTimelineDetail(error, 'en')).toEqual({
      labelKey: 'instances.timeline.detail.error',
      value: 'TIMEOUT',
    })

    const timer = makeEntry({
      event_type: 'TIMER_FIRED',
      description: 'Timer t-42 fired',
    })
    expect(getTimelineDetail(timer, 'en')).toEqual({
      labelKey: 'instances.timeline.detail.timer',
      value: 't-42',
    })

    const child = makeEntry({
      event_type: 'SUB_PROCESS_COMPLETED',
      description: 'Sub-process 11111111-1111-1111-1111-111111111111 completed by Alice Kim',
    })
    expect(getTimelineDetail(child, 'en')).toEqual({
      labelKey: 'instances.timeline.detail.process',
      value: '11111111-1111-1111-1111-111111111111',
    })
  })

  it('names the error type the server does not know in the language of the screen', () => {
    const error = makeEntry({
      event_type: 'EXECUTION_ERROR',
      description: 'Execution error (unknown) reported by Alice Kim',
    })
    expect(getTimelineDetail(error, 'en')?.value).toBe('unknown')
    expect(getTimelineDetail(error, 'ru')?.value).toBe('неизвестно')
    expect(getTimelineDetail(error, 'kk')?.value).toBe('белгісіз')
  })

  it('yields no fact for an event whose sentence carries none', () => {
    // An event of another shape (a script of a tenant) and a sentence that does not match the
    // server's shape yield no fact -- never a wrong one.
    expect(getTimelineDetail(makeEntry(), 'en')).toBeNull()
    expect(
      getTimelineDetail(
        makeEntry({ event_type: 'ATTACHMENT_ATTACHED', description: 'a sentence of another shape' }),
        'en',
      ),
    ).toBeNull()
  })

  it('replaces items on first page and appends items on load more', () => {
    const first = makeEntry({ event_id: 'first-event', sequence_num: 1 })
    const second = makeEntry({ event_id: 'second-event', sequence_num: 2 })
    const third = makeEntry({ event_id: 'third-event', sequence_num: 3 })

    const firstPage = mergeTimelineItems([first], [second], undefined)
    expect(firstPage.map((it) => it.event_id)).toEqual(['second-event'])

    const secondPage = mergeTimelineItems(firstPage, [third], 'TL:c1')
    expect(secondPage.map((it) => it.event_id)).toEqual(['second-event', 'third-event'])
  })
})
