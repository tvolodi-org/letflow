/** Harness fixture of the report builder (L-15 S8): the run panel of a saved report whose
 *  listing holds a field the caller may not read. The server answers that field with the
 *  redaction marker in place of its value (`Letflow.Entities.Query.FieldGrants`, the key kept),
 *  so the cell of that field is empty — the marker is not data.
 *  A shot cannot click, so the fixture opens the report (the deep link `?open=`) and presses
 *  Run. Invented data only. */
import { useEffect, type ReactElement } from 'react'
import { holdHarnessReady } from '../fixtureFetch'
import ReportBuilderPage from '@/pages/entities/ReportBuilderPage'
import type { HarnessScreen } from '../types'

/** The value the server sends for a field the caller may not read
 *  (`web/src/lib/entities/fieldRedaction.ts::FIELD_REDACTED`). */
const REDACTED = '__field_redacted__'

const REPORT = {
  id: 'r1',
  entity_type: 'orders',
  name: 'Orders by status',
  kind: 'report',
  columns: ['status', 'total', 'internal_note'],
  filter: [],
  sort: [{ field: 'status', dir: 'asc' }],
  group_by: [{ field: 'status' }],
  aggregates: [{ fn: 'sum', field: 'total' }],
}

const DEFINITION = {
  id: 'd-orders',
  name: 'orders',
  display_name: 'Order',
  definition: {
    name: 'orders',
    display_name: 'Order',
    fields: [
      { name: 'status', type: 'string' as const, queried: true },
      { name: 'total', type: 'decimal' as const, queried: true },
      { name: 'internal_note', type: 'string' as const, queried: true },
    ],
  },
  content_hash: 'h',
  logical_shape_version: '1',
  artifact_version_id: 'a',
  status: 'active',
  inserted_at: '2026-01-01T00:00:00Z',
}

/** Opens the report and presses Run: the run panel is the state of this screen. */
function RunTheReport({ children }: { children: ReactElement }): ReactElement {
  useEffect(() => {
    const release = holdHarnessReady()
    let tries = 0
    let pressed = false
    const id = window.setInterval(() => {
      tries += 1
      const run = document.querySelector<HTMLButtonElement>('[data-testid="report-run"]')
      if (!pressed && run && !run.disabled) {
        pressed = true
        run.click()
      }
      const drawn = document.querySelector('[data-testid="report-detail"]')
      if ((pressed && drawn) || tries > 250) {
        window.clearInterval(id)
        window.setTimeout(release, 400)
      }
    }, 50)
    return () => {
      window.clearInterval(id)
      release()
    }
  }, [])
  return children
}

export const reportBuilderRedactedScreens: HarnessScreen[] = [
  {
    name: 'report-builder',
    initialPath: '/entities/orders/reports?open=r1',
    routePattern: '/entities/:entityType/reports',
    routes: [
      {
        match: (p, m) => m === 'GET' && p === '/api/v1/entity-views',
        reply: () => ({ status: 200, body: { items: [REPORT] } }),
      },
      {
        match: (p, m) => m === 'GET' && p.startsWith('/api/v1/entity-views/'),
        reply: () => ({ status: 200, body: REPORT }),
      },
      {
        match: (p, m) => m === 'GET' && p === '/api/v1/entities/definitions/active/orders',
        reply: () => ({ status: 200, body: DEFINITION }),
      },
      {
        match: (p, m) => m === 'POST' && p === '/api/v1/entities/query/aggregate',
        reply: () => ({
          status: 200,
          body: { results: [{ group: { status: 'open' }, values: { sum__total: 42 } }] },
        }),
      },
      {
        match: (p, m) => m === 'POST' && p === '/api/v1/entities/query',
        reply: () => ({
          status: 200,
          body: {
            items: [
              {
                record_id: 'x1',
                field_values: { status: 'open', total: 42, internal_note: REDACTED },
                deleted: false,
                entity_def_version: '1',
                last_event_global_seq: 1,
              },
              {
                record_id: 'x2',
                field_values: { status: 'closed', total: 17, internal_note: REDACTED },
                deleted: false,
                entity_def_version: '1',
                last_event_global_seq: 2,
              },
            ],
            next_cursor: null,
          },
        }),
      },
    ],
    render: () => (
      <RunTheReport>
        <ReportBuilderPage />
      </RunTheReport>
    ),
  },
]
