// @vitest-environment jsdom
/**
 * T-5459 — the panels of the page of a running process (the event history, the timeline, the history
 * scrubber, the attachments, the dependencies, the two dialogs) and the release check of the designer
 * took their words from the code, so a Russian or a Kazakh screen showed English sentences.
 *
 * The test walks every one of them in ru and in kk and finds no English sentence: the English wording
 * the code used to carry is pinned below, and none of it may stand in a non-English screen. The second
 * half of the file is the source scan: no component of the list may carry a user-facing literal again.
 */
import { describe, it, expect, vi, afterEach, beforeEach } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { render, screen, cleanup, within, fireEvent } from '@testing-library/react'
import { readFileSync } from 'node:fs'
import path from 'node:path'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { MemoryRouter } from 'react-router-dom'
expect.extend(jestDomMatchers)

import { useUiLocaleStore } from '@/i18n/uiLocaleStore'
import { EventHistoryPanel } from '@/components/instances/EventHistoryPanel'
import { TimelineFeed } from '@/components/instances/TimelineFeed'
import { HistoryScrubber } from '@/components/instances/HistoryScrubber'
import { AttachmentPanel } from '@/components/instances/AttachmentPanel'
import { InstancePinsPanel } from '@/components/instances/InstancePinsPanel'
import { CancelInstanceDialog } from '@/components/instances/CancelInstanceDialog'
import { RebindPinDialog } from '@/components/instances/RebindPinDialog'
import { instancePanelsMessages } from '@/components/instances/instancePanelsMessages'
import ReleaseCheckPanel, { type ReleaseCheckState } from '@/components/canvas/ReleaseCheckPanel'
import type { TimelineEntry } from '@/types/api'

vi.mock('@/hooks/useInstances', () => ({
  useInstanceEvents: () => ({
    data: {
      items: [
        {
          event_id: 'e-1',
          sequence_number: 1,
          event_type: 'INSTANCE_STARTED',
          actor_id: null,
          created_at: '2026-12-30T09:00:00Z',
          payload: {},
        },
        {
          event_id: 'e-2',
          sequence_number: 2,
          event_type: 'TASK_COMPLETED',
          actor_id: null,
          created_at: '2026-12-30T10:00:00Z',
          payload: {},
        },
        {
          // The rebind of a dependency: the panel shows the fields of the event in words, not the
          // dump of the payload (T-5459).
          event_id: 'e-3',
          sequence_number: 3,
          event_type: 'INSTANCE_PINS_REBOUND',
          actor_id: null,
          created_at: '2026-12-30T10:30:00Z',
          payload: {
            reason: 'the service moved to another node',
            entries: [
              { kind: 'catalog_entry', ref: 'service-1', prior_version: '2', new_version: '3' },
            ],
          },
        },
      ],
    },
    isLoading: false,
    error: null,
  }),
  useInstanceTimeline: () => ({
    data: {
      items: [
        {
          // The server sends the literal "system" for the platform
          // (`Letflow.Instances.resolve_actor_display_name/3`): the cell of the history and the
          // details of the rebind show the word of the catalogue instead (T-5459).
          event_id: 'e-3',
          event_type: 'INSTANCE_PINS_REBOUND',
          actor_display_name: 'system',
          timestamp: '2026-12-30T10:30:00Z',
          description: 'Dependencies rebound by system',
          sequence_num: 3,
          task_id: null,
          node_id: null,
          metadata: {},
        },
      ],
    },
  }),
}))

vi.mock('@/hooks/useAttachments', () => ({
  useAttachments: () => ({
    data: {
      items: [
        {
          id: 'att-1',
          instance_id: 'inst-1',
          file_name: 'delivery-note.pdf',
          content_type: 'application/pdf',
          byte_size: 2048,
          uploaded_by: 'lena',
          description: null,
          created_at: '2026-12-30T09:00:00Z',
        },
      ],
    },
    isLoading: false,
    error: null,
  }),
  useDeleteAttachment: () => ({ mutate: vi.fn(), isPending: false }),
  useStorageUsage: () => ({ data: { used_bytes: 2048, allowance_bytes: 1073741824 }, isLoading: false, isError: false }),
  useUploadAttachment: () => ({ mutate: vi.fn(), isPending: false }),
}))

vi.mock('@/hooks/useInstancePins', () => ({
  useInstancePins: () => ({
    data: {
      pins: [
        { kind: 'catalog_entry', ref: 'service-1', version: '3', source: 'resolved' },
        { kind: 'module', ref: 'module-1', version: '2', source: 'rebound' },
        { kind: 'variable_schema', ref: 'vars-1', version: '1', source: 'inherited' },
      ],
    },
    isLoading: false,
    error: null,
  }),
}))

vi.mock('@/api/useTenantScopedQueryKeys', () => ({
  useTenantScopedQueryKeys: () => ({ instances: { all: () => ['instances'] } }),
}))

vi.mock('@/hooks/useToast', () => ({
  useToast: () => ({ success: vi.fn(), error: vi.fn(), info: vi.fn() }),
}))

const TIMELINE_ITEM: TimelineEntry = {
  event_type: 'NODE_ENTERED',
  timestamp: new Date().toISOString(),
  actor_display_name: 'Анна Иванова',
  description: 'Entered HUMAN_TASK submit',
  instance_id: 'inst-1',
  event_id: 'e-3',
  sequence_num: 7,
  task_id: 'task-1',
  node_id: 'submit',
  metadata: { note: 'x' },
}

/** The four phases of the release check, with the word of each phase in Russian and in Kazakh
 *  (T-5459): the panel shows one of them at a time, and every one of them is a word of the
 *  catalogue. */
const RELEASE_CHECK_PHASES: { state: ReleaseCheckState; ru: string; kk: string }[] = [
  {
    state: { phase: 'checking' },
    ru: 'Повторная проверка всех правил…',
    kk: 'Барлық ережелер қайта тексерілуде…',
  },
  {
    state: { phase: 'clean', checkedAt: '2026-12-30T09:00:00Z' },
    ru: 'Все правила прошли повторную проверку',
    kk: 'Барлық ережелер',
  },
  {
    state: {
      phase: 'blocked',
      checkedAt: '2026-12-30T09:00:00Z',
      violations: [{ message: 'x', nodeId: 'a', severity: 'error' }],
    },
    ru: 'Выпуск заблокирован',
    kk: 'Жариялау тоқталды',
  },
  {
    state: { phase: 'error', checkedAt: '2026-12-30T09:00:00Z', message: 'timeout' },
    ru: 'Проверка перед выпуском не удалась',
    kk: 'Жариялауды тексеру сәтсіз болды',
  },
]

/** The English wording the code carried before T-5459. None of it may stand in a ru or a kk screen. */
const ENGLISH_LINES = [
  'All types',
  'Loading event history',
  'Failed to load events',
  'No events match the current filters',
  'Loading timeline',
  'No timeline entries found',
  'Load more',
  'Metadata',
  'Loading storage usage',
  'Storage usage unavailable',
  'No attachments yet',
  'File name',
  'Uploaded by',
  'Uploaded at',
  'Confirm remove?',
  'Attachment uploaded',
  'Attachment removed',
  'Failed to upload attachment',
  'Failed to remove attachment',
  'Chosen automatically',
  'Requested explicitly',
  'Inherited from parent case',
  'Changed via rebind',
  'Variable schema',
  'How it was set',
  'No dependencies recorded for this case',
  'Cancel instance?',
  'This will cancel instance',
  'Instance ID:',
  'Reason (optional)',
  'Confirm cancellation',
  'Cancelling...',
  'Current version:',
  'Target version',
  'Reason (required)',
  'Confirm rebind',
  'Rebinding…',
  'Failed to rebind pin',
  'Failed to rebind the dependency',
  'Changing the version…',
  'Re-checking every rule',
  'All rules passed a fresh check',
  'Release blocked',
  'Release check failed',
  // The words of the one look at the screens of 1 Jan 2027.
  'Cancel the process',
  'Change the version',
  'Choose a file',
  'No file chosen',
  'Current steps',
  'Waiting steps',
  'No timeline entries',
]

function renderPanel(node: React.ReactElement) {
  const qc = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  return render(
    <QueryClientProvider client={qc}>
      <MemoryRouter>{node}</MemoryRouter>
    </QueryClientProvider>,
  )
}

/** Every panel of the list, in the state that shows the most of its words. */
function renderEveryPanel() {
  const seen: string[] = []
  const collect = (node: React.ReactElement, name: string) => {
    const { container } = renderPanel(node)
    seen.push(`${name}: ${container.textContent ?? ''}`)
  }

  collect(<EventHistoryPanel instanceId="inst-1" />, 'event history')
  collect(<TimelineFeed items={[TIMELINE_ITEM]} isLoading={false} hasMore onLoadMore={() => {}} isFetchingMore={false} />, 'timeline')
  collect(
    <HistoryScrubber totalEvents={9} currentPosition={4} onPositionChange={() => {}} isLoading onResumeLive={() => {}} isLiveMode />,
    'history scrubber',
  )
  collect(<AttachmentPanel instanceId="inst-1" />, 'attachments')
  collect(<InstancePinsPanel instanceId="inst-1" />, 'dependencies')
  collect(
    <CancelInstanceDialog open instanceId="inst-1" instanceName="Заявка на закупку" onConfirm={() => {}} onCancel={() => {}} isPending={false} />,
    'the cancel dialog',
  )
  collect(
    <RebindPinDialog open instanceId="inst-1" pin={{ kind: 'catalog_entry', ref: 'service-1', resolved_id: null, version: '3', source: 'resolved' }} onClose={() => {}} onSuccess={() => {}} />,
    'the rebind dialog',
  )
  collect(
    <ReleaseCheckPanel
      state={{
        phase: 'blocked',
        checkedAt: '2026-12-30T09:00:00Z',
        violations: [{ message: 'Step without an assignee', nodeId: 'submit', severity: 'error' }],
      }}
    />,
    'the release check',
  )
  return seen
}

/** The table of the event history: the filter of the panel carries the same words as its rows
 *  (T-5459), so the word of an event is read in the table and not in the whole page. */
function historyTable(): HTMLElement {
  const section = screen.getByTestId('event-history-filter-bar').closest('section')
  if (!section) throw new Error('the filter of the event history is not in a section')
  return within(section as HTMLElement).getByRole('table')
}

/** The row of the table of the history that carries the code of the event. */
function historyRowOf(eventType: string): HTMLElement {
  const row = within(historyTable())
    .getAllByRole('row')
    .find((candidate) => within(candidate).queryByText(eventType) !== null)
  if (!row) throw new Error(`the history carries no row of ${eventType}`)
  return row
}

beforeEach(() => {
  useUiLocaleStore.getState().setLocaleTransient('en')
})

afterEach(() => {
  cleanup()
  vi.clearAllMocks()
  useUiLocaleStore.getState().setLocaleTransient(null)
})

describe('T-5459 — the panels of the page of a running process in ru and kk', () => {
  it.each(['ru', 'kk'] as const)('show no English sentence in %s', (locale) => {
    useUiLocaleStore.getState().setLocaleTransient(locale)

    const seen = renderEveryPanel()
    expect(seen.length).toBeGreaterThan(0)

    for (const line of seen) {
      for (const english of ENGLISH_LINES) {
        expect(line, `${locale}: "${english}" is still shown`).not.toContain(english)
      }
    }
  })

  it('shows the Russian words of the panels', () => {
    useUiLocaleStore.getState().setLocaleTransient('ru')
    renderEveryPanel()

    // The filter of the event history names the events in the same words as the rows below it
    // (T-5459), so the word of an event of the history is read in the table of the history.
    const history = within(historyTable())
    expect(history.getByText('Процесс запущен')).toBeInTheDocument()
    expect(history.getByText('Задача выполнена')).toBeInTheDocument()
    expect(screen.getByText('Шаг начат')).toBeInTheDocument()
    // The avatar of the row names the actor for the screen reader in the language of the screen
    // (T-5459): the English "Actor <name>" is gone.
    expect(screen.getByTestId('actor-avatar')).toHaveAttribute('aria-label', 'Автор Анна Иванова')
  })

  it('shows the Kazakh words of the panels', () => {
    useUiLocaleStore.getState().setLocaleTransient('kk')
    renderEveryPanel()

    const history = within(historyTable())
    expect(history.getByText('Процесс іске қосылды')).toBeInTheDocument()
    expect(history.getByText('Тапсырма орындалды')).toBeInTheDocument()
    expect(screen.getByText('Қадам басталды')).toBeInTheDocument()
    // The avatar of the row names the actor for the screen reader in the language of the screen
    // (T-5459): the English "Actor <name>" is gone.
    expect(screen.getByTestId('actor-avatar')).toHaveAttribute('aria-label', 'Орындаушы Анна Иванова')
  })

  it.each([
    ['ru', 'система'],
    ['kk', 'жүйе'],
  ] as const)('names the platform in the cell of the history in %s', (locale, word) => {
    useUiLocaleStore.getState().setLocaleTransient(locale)
    renderPanel(<EventHistoryPanel instanceId="inst-1" />)

    // The server sends the literal "system" for the platform
    // (`Letflow.Instances.resolve_actor_display_name/3`): the cell of the history shows the word
    // of the catalogue, and the English literal stands nowhere on the screen (T-5459).
    const row = historyRowOf('INSTANCE_PINS_REBOUND')
    expect(row.textContent).toContain(word)
    expect(row.textContent).not.toContain('system')
  })

  it.each([
    ['ru', 'Исполнитель', 'Причина'],
    ['kk', 'Орындаушы', 'Себебі'],
  ] as const)('names the fields of the rebind of a dependency in %s', (locale, by, reason) => {
    useUiLocaleStore.getState().setLocaleTransient(locale)
    renderPanel(<EventHistoryPanel instanceId="inst-1" />)

    // The row of a rebind shows the fields of the event in words, not the dump of the payload
    // (T-5459): the words of "By:" and "Reason:" are the catalogue's.
    const rebind = within(screen.getByTestId('rebind-event-details'))
    expect(rebind.getByText(new RegExp(by))).toBeInTheDocument()
    expect(rebind.getByText(new RegExp(reason))).toBeInTheDocument()
  })

  it.each(['ru', 'kk'] as const)('shows the word of every phase of the release check in %s', (locale) => {
    useUiLocaleStore.getState().setLocaleTransient(locale)

    for (const phase of RELEASE_CHECK_PHASES) {
      cleanup()
      renderPanel(<ReleaseCheckPanel state={phase.state} />)
      expect(screen.getByTestId('release-check-panel')).toHaveTextContent(
        locale === 'ru' ? phase.ru : phase.kk,
      )
    }
  })

  it('says in Kazakh that the process will be stopped, not that it is stopped', () => {
    useUiLocaleStore.getState().setLocaleTransient('kk')
    renderPanel(
      <CancelInstanceDialog
        open
        instanceId="inst-1"
        instanceName="Заявка на закупку"
        onConfirm={() => {}}
        onCancel={() => {}}
        isPending={false}
      />,
    )

    // T-5459: the sentence of the confirmation is in the future — the user is asked to confirm it,
    // the process is not stopped yet.
    expect(screen.getByText(/«Заявка на закупку» процесі тоқтатылады\./)).toBeInTheDocument()
    expect(screen.queryByText(/тоқтатылды\./)).not.toBeInTheDocument()
  })

  it('names the event under the pointer of the history scrubber in Kazakh', () => {
    useUiLocaleStore.getState().setLocaleTransient('kk')
    renderPanel(
      <HistoryScrubber totalEvents={9} currentPosition={4} onPositionChange={() => {}} isLoading={false} onResumeLive={() => {}} isLiveMode />,
    )

    // jsdom measures the track as 0 px wide, so a pointer to the right of it stands on the last event.
    const track = document.querySelector('[tabindex="0"]')
    if (!track) throw new Error('the scrubber has no track')
    fireEvent.mouseMove(track, { clientX: 10 })

    expect(screen.getByText('9-оқиға')).toBeInTheDocument()
  })

  it.each([
    ['ru', /^Период: 30-12-2026/],
    ['kk', /^Аралығы: 30-12-2026/],
  ] as const)('names the applied range of dates of the history in %s', (locale, range) => {
    useUiLocaleStore.getState().setLocaleTransient(locale)
    renderPanel(<EventHistoryPanel instanceId="inst-1" />)

    const [date, time] = Array.from(screen.getByTestId('event-history-filter-bar').querySelectorAll('input'))
    fireEvent.change(date, { target: { value: '30-12-2026' } })
    fireEvent.change(time, { target: { value: '09:00' } })
    fireEvent.click(screen.getByTestId('event-history-apply'))

    expect(screen.getByText(range)).toBeInTheDocument()
  })

  it('says in Russian that the process is being stopped, not that the action is abandoned', () => {
    useUiLocaleStore.getState().setLocaleTransient('ru')
    renderPanel(
      <CancelInstanceDialog open instanceId="inst-1" instanceName="x" onConfirm={() => {}} onCancel={() => {}} isPending />,
    )

    // "Отмена" means "close without doing" (design point 1), so the progress of the red button is a verb.
    expect(screen.getByRole('button', { name: 'Отменяется…' })).toBeInTheDocument()
    expect(screen.queryByText('Отмена…')).not.toBeInTheDocument()
  })

  it.each([
    ['en', 'Changing the version…', 'Failed to change the version.'],
    ['ru', 'Смена версии…', 'Не удалось сменить версию.'],
    ['kk', 'Нұсқа өзгертілуде…', 'Нұсқаны өзгерту мүмкін болмады.'],
  ] as const)('uses the verb of the dialog of the version for its progress and failure in %s', (locale, busy, failed) => {
    expect(instancePanelsMessages[locale]['instances.rebind.rebinding']).toBe(busy)
    expect(instancePanelsMessages[locale]['instances.rebind.failed']).toBe(failed)
  })

  it('announces the name of the chosen file to a screen reader', () => {
    renderPanel(<AttachmentPanel instanceId="inst-1" />)

    expect(screen.getByTestId('attachment-file-name')).toHaveAttribute('aria-live', 'polite')
  })

  it('names the events of the filter of the history in the language of the screen', () => {
    useUiLocaleStore.getState().setLocaleTransient('ru')
    renderPanel(<EventHistoryPanel instanceId="inst-1" />)

    // The filter names the events in words, as the rows below it do (T-5459); the code of the
    // event stays the VALUE of the option, so the query of the filter sends the code.
    const select = screen.getByTestId('event-history-filter-bar').querySelector('select')
    if (!select) throw new Error('the filter of the event history has no select')
    const options = Array.from(select.querySelectorAll('option')).map((option) => ({
      label: option.textContent ?? '',
      value: option.value,
    }))
    expect(options).toContainEqual({ label: 'Процесс запущен', value: 'INSTANCE_STARTED' })
    expect(options).toContainEqual({ label: 'Задача выполнена', value: 'TASK_COMPLETED' })
  })

  it('shows the count of the problems of the release check in the plural form of the language', () => {
    useUiLocaleStore.getState().setLocaleTransient('ru')
    render(
      <ReleaseCheckPanel
        state={{ phase: 'blocked', checkedAt: '2026-12-30T09:00:00Z', violations: [{ message: 'x', nodeId: 'a', severity: 'error' }] }}
      />,
    )
    expect(screen.getByText(/1 проблема/)).toBeInTheDocument()
    cleanup()

    useUiLocaleStore.getState().setLocaleTransient('ru')
    render(
      <ReleaseCheckPanel
        state={{ phase: 'blocked', checkedAt: '2026-12-30T09:00:00Z', violations: [{ message: 'x', nodeId: 'a', severity: 'error' }, { message: 'y', nodeId: 'b', severity: 'error' }] }}
      />,
    )
    expect(screen.getByText(/2 проблемы/)).toBeInTheDocument()
    cleanup()

    useUiLocaleStore.getState().setLocaleTransient('ru')
    render(
      <ReleaseCheckPanel
        state={{ phase: 'blocked', checkedAt: '2026-12-30T09:00:00Z', violations: [{ message: 'x', nodeId: 'a', severity: 'error' }, { message: 'y', nodeId: 'b', severity: 'error' }, { message: 'z', nodeId: 'c', severity: 'error' }] }}
      />,
    )
    expect(screen.getByText(/3 проблемы/)).toBeInTheDocument()
  })
})

/** The files of the panels: none of them may carry a user-facing literal again. */
const PANEL_SOURCES = [
  'components/instances/EventHistoryPanel.tsx',
  'components/instances/ActorAvatar.tsx',
  'components/instances/EventJsonExpandable.tsx',
  'components/instances/RebindEventDetails.tsx',
  'components/instances/TimelineFeed.tsx',
  'components/instances/TimelineFeedItem.tsx',
  'components/instances/HistoryScrubber.tsx',
  'components/instances/AttachmentPanel.tsx',
  'components/instances/InstancePinsPanel.tsx',
  'components/instances/CancelInstanceDialog.tsx',
  'components/instances/RebindPinDialog.tsx',
  'components/canvas/ReleaseCheckPanel.tsx',
  'pages/instances/timelineUtils.ts',
]

/** Literal text sitting directly between two tags. */
const JSX_TEXT_NODE = /(?<![=-])>\s*[A-Za-z][A-Za-z '.,\s-]{2,}?\s*</g
/** A user-visible attribute given a literal string rather than a message. */
const LITERAL_ATTRIBUTE = /\s(?:placeholder|aria-label|title|alt)="[^"{]+"/g

function read(rel: string): string {
  return readFileSync(path.resolve(__dirname, '../../..', rel), 'utf-8')
}

describe('T-5459 — no component of the panels carries a user-facing literal', () => {
  it.each(PANEL_SOURCES)('%s has no hard-coded user-facing string', (rel) => {
    const source = read(rel)
    expect([...(source.match(JSX_TEXT_NODE) ?? []), ...(source.match(LITERAL_ATTRIBUTE) ?? [])]).toEqual([])
  })

  it('the scanner FAILS on a seeded hard-coded string fixture', () => {
    const seeded = '<p>Loading timeline</p>\n<input placeholder="Event type" />'
    expect([...(seeded.match(JSX_TEXT_NODE) ?? []), ...(seeded.match(LITERAL_ATTRIBUTE) ?? [])].length).toBeGreaterThanOrEqual(2)
  })
})
