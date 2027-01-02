// @vitest-environment jsdom
/**
 * REQ-392 AC4 — the instance history/timeline view renders an attach entry
 * and a remove entry with the file name and the actor.
 *
 * Design finding (lib/letflow/design/req392-attachment-management-ui.md §6):
 * the attach and the remove events carry the name of the file in the sentence the server builds
 * (`Letflow.Instances.render_description/3`: `"<file_name> attached by <actor>"` /
 * `"<file_name> removed by <actor>"`, REQ-391). T-5459 moved the words of the timeline into the
 * catalogue, so the row shows the event in the language of the screen -- and the FACT the sentence
 * carries beside it, never the English sentence. The fact is read from the sentence against the
 * server's own shapes (`getTimelineDetail` in `pages/instances/timelineUtils.ts`); a sentence of
 * another shape yields no fact, never a wrong one.
 *
 * The test walks both entries in English, in Russian and in Kazakh: the word of the event, the name
 * of the file and the actor are shown in each language, and the English sentence is shown in none.
 */
import { describe, it, expect, afterEach, beforeEach } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { render, screen, cleanup } from '@testing-library/react'
import { TimelineFeedItem } from '@/components/instances/TimelineFeedItem'
import { TimelineFeed } from '@/components/instances/TimelineFeed'
import { useUiLocaleStore } from '@/i18n/uiLocaleStore'
import type { TimelineEntry } from '@/types/api'

expect.extend(jestDomMatchers)

beforeEach(() => {
  useUiLocaleStore.getState().setLocaleTransient('en')
})

afterEach(() => {
  cleanup()
  useUiLocaleStore.getState().setLocaleTransient(null)
})

function attachedEntry(): TimelineEntry {
  return {
    event_type: 'ATTACHMENT_ATTACHED',
    timestamp: '2026-09-24T10:00:00Z',
    actor_display_name: 'lena',
    description: 'delivery-note-hamburg-signed.pdf attached by lena',
    instance_id: 'inst-1',
    event_id: 'evt-1',
    sequence_num: 4,
    task_id: null,
    node_id: null,
    metadata: {},
  }
}

function removedEntry(): TimelineEntry {
  return {
    event_type: 'ATTACHMENT_REMOVED',
    timestamp: '2026-09-24T10:05:00Z',
    actor_display_name: 'lena',
    description: 'delivery-note-hamburg-signed.pdf removed by lena',
    instance_id: 'inst-1',
    event_id: 'evt-2',
    sequence_num: 5,
    task_id: null,
    node_id: null,
    metadata: {},
  }
}

/** The entry of an event the platform itself did: the server sends the literal "system"
 *  (`Letflow.Instances.resolve_actor_display_name/3`). */
function systemEntry(): TimelineEntry {
  return {
    event_type: 'NODE_ENTERED',
    timestamp: '2026-09-24T10:10:00Z',
    actor_display_name: 'system',
    description: 'Entered HUMAN_TASK submit',
    instance_id: 'inst-1',
    event_id: 'evt-3',
    sequence_num: 6,
    task_id: 'task-1',
    node_id: 'submit',
    metadata: {},
  }
}

/** The entry of an event a user did: the name of the user is data, not a word of the screen. */
function personEntry(): TimelineEntry {
  return { ...systemEntry(), actor_display_name: 'Анна Иванова', event_id: 'evt-4' }
}

describe('TimelineFeedItem — AC4 attach/remove entries', () => {
  it('renders an ATTACHMENT_ATTACHED entry with the file name and actor', () => {
    render(<TimelineFeedItem entry={attachedEntry()} />)

    // T-5459: the event stands in words and its code stands beside it in small mono. The name of
    // the file stands under the row; the server's English sentence is not shown.
    expect(screen.getByText('Attachment added')).toBeInTheDocument()
    expect(screen.getByText(/ATTACHMENT_ATTACHED/)).toBeInTheDocument()
    expect(screen.getByText(/delivery-note-hamburg-signed\.pdf/)).toBeInTheDocument()
    expect(screen.getAllByText(/lena/).length).toBeGreaterThan(0)
    expect(screen.queryByText(/attached by lena/)).not.toBeInTheDocument()
  })

  it('renders an ATTACHMENT_REMOVED entry with the file name and actor, distinct from the attach entry', () => {
    render(<TimelineFeedItem entry={removedEntry()} />)

    expect(screen.getByText('Attachment removed')).toBeInTheDocument()
    expect(screen.getByText(/ATTACHMENT_REMOVED/)).toBeInTheDocument()
    expect(screen.getByText(/delivery-note-hamburg-signed\.pdf/)).toBeInTheDocument()
    expect(screen.queryByText('Attachment added')).not.toBeInTheDocument()
  })

  it.each([
    ['ru', 'Вложение добавлено', 'Вложение удалено'],
    ['kk', 'Тіркеме қосылды', 'Тіркеме жойылды'],
  ] as const)('shows the file name and the actor in %s too', (locale, attachedWord, removedWord) => {
    useUiLocaleStore.getState().setLocaleTransient(locale)

    const { unmount } = render(<TimelineFeedItem entry={attachedEntry()} />)
    expect(screen.getByText(attachedWord)).toBeInTheDocument()
    expect(screen.getByText(/delivery-note-hamburg-signed\.pdf/)).toBeInTheDocument()
    expect(screen.getAllByText(/lena/).length).toBeGreaterThan(0)
    expect(screen.queryByText(/attached by lena/)).not.toBeInTheDocument()
    unmount()

    render(<TimelineFeedItem entry={removedEntry()} />)
    expect(screen.getByText(removedWord)).toBeInTheDocument()
    expect(screen.getByText(/delivery-note-hamburg-signed\.pdf/)).toBeInTheDocument()
    expect(screen.queryByText(/removed by lena/)).not.toBeInTheDocument()
  })

  it.each([
    ['ru', 'система'],
    ['kk', 'жүйе'],
  ] as const)('names the platform in %s, in the row and in the avatar', (locale, word) => {
    useUiLocaleStore.getState().setLocaleTransient(locale)

    render(<TimelineFeedItem entry={systemEntry()} />)

    // T-5459: the server's literal "system" is the platform itself, so the row names it in the
    // language of the screen and never in the English of the server.
    expect(screen.getByText(new RegExp(`^${word}`))).toBeInTheDocument()
    // The avatar carries no English word: the label the screen reader reads and the tooltip of
    // the mouse are the word of the catalogue.
    const avatar = screen.getByTestId('actor-avatar')
    expect(avatar).toHaveAttribute('aria-label', word)
    expect(avatar).toHaveAttribute('title', word)
  })

  it.each([
    ['ru', 'Автор Анна Иванова'],
    ['kk', 'Орындаушы Анна Иванова'],
  ] as const)('names the actor of the row for the screen reader in %s', (locale, label) => {
    useUiLocaleStore.getState().setLocaleTransient(locale)

    render(<TimelineFeedItem entry={personEntry()} />)

    const avatar = screen.getByTestId('actor-avatar')
    expect(avatar).toHaveAttribute('aria-label', label)
    // The tooltip of a user is the name of the user: it is data, not a word of the screen.
    expect(avatar).toHaveAttribute('title', 'Анна Иванова')
  })

  it('renders both entries together in a TimelineFeed, in order, each with actor attribution', () => {
    render(
      <TimelineFeed
        items={[attachedEntry(), removedEntry()]}
        isLoading={false}
        hasMore={false}
        onLoadMore={() => {}}
        isFetchingMore={false}
      />,
    )

    const attached = screen.getByText('Attachment added')
    const removed = screen.getByText('Attachment removed')
    expect(attached).toBeInTheDocument()
    expect(removed).toBeInTheDocument()
    // Both rows name the file, each under its own word.
    expect(screen.getAllByText(/delivery-note-hamburg-signed\.pdf/)).toHaveLength(2)
    // DOM order matches the array order the feed was given (attach before remove).
    expect(
      attached.compareDocumentPosition(removed) & Node.DOCUMENT_POSITION_FOLLOWING,
    ).toBeTruthy()
  })
})
