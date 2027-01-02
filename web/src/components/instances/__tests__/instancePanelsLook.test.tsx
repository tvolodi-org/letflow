// @vitest-environment jsdom
/**
 * T-5459 — the one look at the screens of 1 Jan 2027 (the list of the chief designer in
 * `docs/design-gui-audit-tasks.md`, "After the one look at the screens of T-5459"). Six points:
 * the red button says what it does, the attachments have their own file button, the timeline without
 * events says so, one word for a step, the rebind dialog names the version, and the table of the event
 * history scrolls inside its own frame on a phone.
 *
 * The walk of the panels in ru and kk (that no English sentence stands) is in
 * `instancePanelsLocale.test.tsx`; this file holds the points of that look, each with its own assertion.
 */
import { describe, it, expect, vi, afterEach, beforeEach } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { render, screen, cleanup, fireEvent } from '@testing-library/react'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { MemoryRouter } from 'react-router-dom'
expect.extend(jestDomMatchers)

import { useUiLocaleStore } from '@/i18n/uiLocaleStore'
import { EventHistoryPanel } from '@/components/instances/EventHistoryPanel'
import { TimelineFeed } from '@/components/instances/TimelineFeed'
import { HistoryScrubber } from '@/components/instances/HistoryScrubber'
import { AttachmentPanel } from '@/components/instances/AttachmentPanel'
import { CancelInstanceDialog } from '@/components/instances/CancelInstanceDialog'
import { RebindPinDialog } from '@/components/instances/RebindPinDialog'
import type { TimelineEntry } from '@/types/api'

/** The numbers of the storage line; a test sets them to "not known". */
const storage = vi.hoisted(() => ({
  usage: { used_bytes: 2048, allowance_bytes: 1073741824 } as {
    used_bytes?: number
    allowance_bytes?: number
  },
}))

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
      ],
    },
    isLoading: false,
    error: null,
  }),
  useInstanceTimeline: () => ({ data: { items: [] } }),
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
  useStorageUsage: () => ({ data: storage.usage, isLoading: false, isError: false }),
  useUploadAttachment: () => ({ mutate: vi.fn(), isPending: false }),
}))

vi.mock('@/hooks/useInstancePins', () => ({
  useInstancePins: () => ({
    data: {
      pins: [{ kind: 'catalog_entry', ref: 'service-billing', version: '3', source: 'resolved' }],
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
  timestamp: '2026-12-30T10:00:00Z',
  actor_display_name: 'Анна Иванова',
  description: 'Entered HUMAN_TASK submit',
  instance_id: 'inst-1',
  event_id: 'e-3',
  sequence_num: 7,
  task_id: null,
  node_id: 'submit',
  metadata: {},
}

function renderPanel(node: React.ReactElement) {
  const qc = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  return render(
    <QueryClientProvider client={qc}>
      <MemoryRouter>{node}</MemoryRouter>
    </QueryClientProvider>,
  )
}

beforeEach(() => {
  useUiLocaleStore.getState().setLocaleTransient('en')
  storage.usage = { used_bytes: 2048, allowance_bytes: 1073741824 }
})

afterEach(() => {
  cleanup()
  vi.clearAllMocks()
  useUiLocaleStore.getState().setLocaleTransient(null)
})

describe('T-5459 — the red button says what it does (point 1)', () => {
  it('the red button of the dialog says what it does, in every language', () => {
    useUiLocaleStore.getState().setLocaleTransient('en')
    renderPanel(
      <CancelInstanceDialog open instanceId="inst-1" instanceName="Purchase request" onConfirm={() => {}} onCancel={() => {}} isPending={false} />,
    )
    expect(screen.getByRole('button', { name: 'Cancel the process' })).toBeInTheDocument()
    cleanup()

    useUiLocaleStore.getState().setLocaleTransient('ru')
    renderPanel(
      <CancelInstanceDialog open instanceId="inst-1" instanceName="Заявка на закупку" onConfirm={() => {}} onCancel={() => {}} isPending={false} />,
    )
    expect(screen.getByRole('button', { name: 'Отменить процесс' })).toBeInTheDocument()
    cleanup()

    useUiLocaleStore.getState().setLocaleTransient('kk')
    renderPanel(
      <CancelInstanceDialog open instanceId="inst-1" instanceName="Заявка на закупку" onConfirm={() => {}} onCancel={() => {}} isPending={false} />,
    )
    expect(screen.getByRole('button', { name: 'Процесті тоқтату' })).toBeInTheDocument()
  })

  it('the name of the process in the dialog stands in quotes', () => {
    useUiLocaleStore.getState().setLocaleTransient('ru')
    renderPanel(
      <CancelInstanceDialog open instanceId="inst-1" instanceName="Заявка на закупку" onConfirm={() => {}} onCancel={() => {}} isPending={false} />,
    )
    expect(screen.getByText(/Процесс «Заявка на закупку» будет отменён/)).toBeInTheDocument()
  })
})

describe('T-5459 — the attachments have their own file button (point 2)', () => {
  it('the panel shows its own button and its own word for the file', () => {
    useUiLocaleStore.getState().setLocaleTransient('ru')
    renderPanel(<AttachmentPanel instanceId="inst-1" />)

    expect(screen.getByRole('button', { name: 'Выбрать файл' })).toBeInTheDocument()
    expect(screen.getByTestId('attachment-file-name')).toHaveTextContent('Файл не выбран')
    // The native field stays: the button opens it.
    expect(screen.getByTestId('attachment-file-input')).toBeInTheDocument()
  })

  it('the native field leaves the tab order, and the visible button opens it', () => {
    // The gui_review of 2 Jan 2027: the native field is invisible (opacity 0, one pixel), but it
    // was in the tab order — a keyboard user tabbed to a control with no visible focus ring
    // (design rule 6). It leaves the tab order; the visible button opens the file dialog.
    useUiLocaleStore.getState().setLocaleTransient('ru')
    renderPanel(<AttachmentPanel instanceId="inst-1" />)

    const input = screen.getByTestId('attachment-file-input') as HTMLInputElement
    expect(input.tabIndex).toBe(-1)
    expect(input).toHaveAttribute('aria-hidden', 'true')

    const open = vi.fn()
    input.click = open
    fireEvent.click(screen.getByRole('button', { name: 'Выбрать файл' }))
    expect(open).toHaveBeenCalledTimes(1)
  })

  it('the name of the chosen file stands beside the button', () => {
    useUiLocaleStore.getState().setLocaleTransient('kk')
    renderPanel(<AttachmentPanel instanceId="inst-1" />)

    const input = screen.getByTestId('attachment-file-input') as HTMLInputElement
    Object.defineProperty(input, 'files', { value: [{ name: 'invoice.pdf' }], configurable: true })
    fireEvent.change(input)

    expect(screen.getByTestId('attachment-file-name')).toHaveTextContent('invoice.pdf')
  })

  it('the storage line is not shown while the numbers are not known', () => {
    useUiLocaleStore.getState().setLocaleTransient('ru')
    storage.usage = { used_bytes: undefined, allowance_bytes: undefined }
    renderPanel(<AttachmentPanel instanceId="inst-1" />)

    expect(screen.getByTestId('attachment-storage-usage').textContent).toBe('')
  })

  it('the storage line is shown when the numbers are known', () => {
    useUiLocaleStore.getState().setLocaleTransient('ru')
    renderPanel(<AttachmentPanel instanceId="inst-1" />)

    expect(screen.getByTestId('attachment-storage-usage').textContent).toContain('Использовано')
  })
})

describe('T-5459 — the timeline without events (point 3)', () => {
  it('the scrubber shows neither a slider nor an "Event 1 of 0"', () => {
    useUiLocaleStore.getState().setLocaleTransient('ru')
    const { container } = renderPanel(
      <HistoryScrubber totalEvents={0} currentPosition={0} onPositionChange={() => {}} />,
    )

    expect(container.textContent).toBe('')
    expect(container.querySelector('[role="slider"]')).toBeNull()
  })

  it('the timeline says that it has no entries', () => {
    useUiLocaleStore.getState().setLocaleTransient('ru')
    renderPanel(<TimelineFeed items={[]} isLoading={false} hasMore={false} onLoadMore={() => {}} isFetchingMore={false} />)

    expect(screen.getByText('Записей хронологии нет.')).toBeInTheDocument()
  })
})

describe('T-5459 — one word for a step (point 4)', () => {
  it('the timeline calls the node a step', () => {
    useUiLocaleStore.getState().setLocaleTransient('ru')
    renderPanel(<TimelineFeed items={[TIMELINE_ITEM]} isLoading={false} hasMore={false} onLoadMore={() => {}} isFetchingMore={false} />)

    expect(screen.getByText(/Шаг submit/)).toBeInTheDocument()
    expect(screen.queryByText(/Узел submit/)).toBeNull()
  })
})

describe('T-5459 — the rebind dialog names the version (point 5)', () => {
  it('the title of the dialog names the version and its button says what it does', () => {
    useUiLocaleStore.getState().setLocaleTransient('ru')
    renderPanel(
      <RebindPinDialog
        open
        instanceId="inst-1"
        pin={{ kind: 'catalog_entry', ref: 'service-billing', resolved_id: null, version: '3', source: 'resolved' }}
        onClose={() => {}}
        onSuccess={() => {}}
      />,
    )

    expect(screen.getByRole('heading', { name: 'Сменить версию: service-billing' })).toBeInTheDocument()
    expect(screen.getByRole('button', { name: 'Сменить версию' })).toBeInTheDocument()
  })
})

describe('T-5459 — the table of the event history scrolls in its own frame (point 6)', () => {
  it('the table stands in a frame that scrolls sideways, and keeps a width of its own', () => {
    useUiLocaleStore.getState().setLocaleTransient('ru')
    const { container } = renderPanel(<EventHistoryPanel instanceId="inst-1" />)

    const table = container.querySelector('table')
    expect(table).not.toBeNull()
    expect(table?.parentElement?.style.overflowX).toBe('auto')
    expect(table?.style.minWidth).toBe('640px')
  })

  it('the section of the panel takes no width of its own, so the page never scrolls sideways', () => {
    // The section is an item of the grid of the content column (`.lf-content`): without
    // `min-width: 0` it takes the width of its widest child — the table of 640 px — and the page
    // itself scrolls sideways on a phone (the measure of 1 Jan 2027: the document of the harness
    // screen was 656 px in a window of 390 px).
    useUiLocaleStore.getState().setLocaleTransient('ru')
    const { container } = renderPanel(<EventHistoryPanel instanceId="inst-1" />)

    const section = container.querySelector('section')
    expect(section).not.toBeNull()
    // jsdom writes the number zero as '0', the browser as '0px'.
    expect(['0', '0px']).toContain(section?.style.minWidth)
  })
})
