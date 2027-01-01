/** Harness fixtures of the change of kind document screens (T-1336 / C16). Invented data only. Own file (one registry
 *  line). Masters of the stock side (item, unit, lot) are answered here; the rest comes from the asset documents routes. */
import { useEffect, type ReactElement } from 'react'
import type { EntityRecord } from '@/types/api'
import DocumentNewPage from '@/modules/assets/documents/DocumentNewPage'
import DocumentPage from '@/modules/assets/documents/DocumentPage'
import type { FixtureRoute, HarnessScreen } from '../types'
import { holdHarnessReady } from '../fixtureFetch'
import { OpenCellPicker } from './assetsDocumentsOpening'
import { ClickIssueTwice } from './assetsDocumentsIssueRefused'
import { ClickButton, EDIT_LABELS, OpenReverse, SAVE_LABELS, routes as baseRoutes, withAuth } from './assetsDocuments'

const rec = (id: string, type: string, fields: Record<string, unknown>): EntityRecord => ({
  record_id: id, entity_type: type, field_values: { active: true, ...fields }, deleted: false, entity_def_version: '1', last_event_global_seq: 1,
})
const MASTERS: Record<string, EntityRecord[]> = {
  catalog_item: [
    rec('i1', 'catalog_item', { code: 'CH-01', name: 'Office chair', base_uom_id: 'm1', tracking_policy: 'none' }),
    rec('i2', 'catalog_item', { code: 'MON-27', name: 'Monitor 27 inch', base_uom_id: 'm1', tracking_policy: 'lot' }),
  ],
  catalog_uom: [rec('m1', 'catalog_uom', { code: 'pcs' })],
  catalog_lot: [rec('lot1', 'catalog_lot', { code: 'LOT-2026-07', item_id: 'i2' })],
}

const line = (n: number, over: Record<string, unknown>) => ({
  line_id: `kc${n}`, line_no: n, quantity: '5.000000000', catalog_item_id: 'i1', catalog_uom_id: 'm1', catalog_lot_id: null,
  stock_location_id: 'l1', stock_responsible_id: 'e1', target_kind: 'low_value', asset_org_unit_id: null, asset_location_id: 'l1',
  material_responsible_id: 'e2', actual_user_id: 'e2', inventory_number: `LV-0${200 + n}`, asset_name: 'Office chair for the open space', ...over,
})
const head = {
  kind: 'kind_change', org_unit_id: 'u1', event_time: '2026-11-03T09:15:00Z', reason_text: 'Chairs moved from stock to the asset register', note: null,
}
const KC_LINES = [line(1, {}), line(2, { catalog_item_id: 'i2', catalog_lot_id: 'lot1', quantity: '1.000000000', target_kind: 'fixed', inventory_number: 'FA-0301', asset_name: 'Monitor 27 inch', asset_org_unit_id: 'u2' })]
const DOCS: Record<string, Record<string, unknown>> = {
  'kc-draft': { id: 'kc-draft', state: 'draft', number: null, ...head, lines: KC_LINES },
  'kc-issued': { id: 'kc-issued', state: 'issued', number: 'AKC-2026-000004', issued_at: '2026-11-03T09:30:00Z', ...head, lines: KC_LINES },
  'kc-posted': {
    id: 'kc-posted', state: 'posted', number: 'AKC-2026-000004', issued_at: '2026-11-03T09:30:00Z', posted_at: '2026-11-03T10:00:00Z',
    posted_by: '5c1f0d2e-7a3b-4c4d-8e9f-0a1b2c3d4e5f', ...head,
    lines: [{ ...KC_LINES[0], asset_card_id: 'a3' }, { ...KC_LINES[1], asset_card_id: 'a1' }],
  },
  // REQ-761: a reversed change of kind (the pair reversal of REQ-760 part 3B: both entries are reversed).
  'kc-reversed': {
    id: 'kc-reversed', state: 'reversed', number: 'AKC-2026-000004', issued_at: '2026-11-03T09:30:00Z', posted_at: '2026-11-03T10:00:00Z',
    posted_by: '5c1f0d2e-7a3b-4c4d-8e9f-0a1b2c3d4e5f', reversed_at: '2026-11-04T08:00:00Z',
    reversed_by: '5c1f0d2e-7a3b-4c4d-8e9f-0a1b2c3d4e5f', ...head,
    lines: [{ ...KC_LINES[0], asset_card_id: 'a3' }, { ...KC_LINES[1], asset_card_id: 'a1' }],
  },
  'kc-empty': { id: 'kc-empty', state: 'draft', number: null, ...head, lines: [] },
}

const routes: FixtureRoute[] = [
  {
    match: (path, method) => path === '/api/v1/entities/query' && method === 'POST',
    reply: (state, p, body) => {
      const b = (body ?? {}) as { entity_type?: string; filters?: { field: string; op: string; value?: unknown }[] }
      const items = MASTERS[b.entity_type ?? '']
      if (items === undefined) return baseRoutes[0]!.reply(state, p, body)
      const ids = b.filters?.find((f) => f.field === 'record_id')?.value
      const own = Array.isArray(ids) ? items.filter((r) => ids.includes(r.record_id)) : state === 'empty' ? [] : items
      return { status: 200, body: { items: own, next_cursor: null } }
    },
  },
  {
    match: (path, method) => path.startsWith('/api/v1/modules/assets/documents/kc-') && method === 'GET',
    reply: (_s, path) => {
      const doc = DOCS[decodeURIComponent(path.split('/').pop() ?? '')]
      return doc ? { status: 200, body: doc } : { status: 404, body: { error: 'not_found' } }
    },
  },
  ...baseRoutes,
]

const creating = (name: string, extra?: (el: React.ReactElement) => React.ReactElement): HarnessScreen => ({
  name, routes, initialPath: '/new?kind=kind_change', routePattern: '/new', render: () => withAuth((extra ?? ((e) => e))(<DocumentNewPage />)),
})
const view = (name: string, id: string, extra?: (el: React.ReactElement) => React.ReactElement): HarnessScreen => ({
  name, routes, initialPath: `/${id}`, routePattern: '/:id', render: () => withAuth((extra ?? ((e) => e))(<DocumentPage />)),
})

/** REQ-761: the save of the draft is refused with the missing stock of the place (the first line). */
const routesRefused: FixtureRoute[] = [
  {
    match: (path, method) => path.startsWith('/api/v1/modules/assets/documents/') && method === 'PUT',
    reply: () => ({ status: 422, body: { reason: 'insufficient_stock', line_no: 1 } }),
  },
  ...routes,
]

/** Harness only: the button whose label is one of these (the shots run in en, ru and kk). */
const button = (labels: string[]): HTMLElement | undefined =>
  Array.from(document.querySelectorAll('button')).find((b) => labels.includes(b.textContent?.trim() ?? ''))

/** Harness only: the lines editor in the line-by-line mode with the line of the screen open (the editor is the table
 *  on a wide screen: the open line is the only place where the refusal of the server is read in words). */
function OpenLine({ line, children }: { line: number; children: ReactElement }): ReactElement {
  useEffect(() => {
    const release = holdHarnessReady()
    let stage = 0
    const id = window.setInterval(() => {
      if (stage === 0) {
        const mode = document.querySelector<HTMLElement>('[data-testid="mode-form"]')
        // a phone has no mode switch: the editor is line by line there
        if (mode) {
          mode.click()
          stage = 1
        } else stage = 1
        return
      }
      const row = document.querySelectorAll<HTMLElement>('[data-testid="line-saved-row"]')[line - 1]
      if (row) {
        row.click()
        window.clearInterval(id)
        release()
      }
    }, 150)
    return () => {
      window.clearInterval(id)
      release()
    }
  }, [line])
  return children
}

/** Harness only: the edit form of the draft, the save refused, and the refused line open (REQ-761). */
function RefusedLine({ children }: { children: ReactElement }): ReactElement {
  useEffect(() => {
    const release = holdHarnessReady()
    let stage = 0
    const id = window.setInterval(() => {
      if (stage === 0) {
        const edit = button(EDIT_LABELS)
        if (edit) {
          edit.click()
          stage = 1
        }
        return
      }
      if (stage === 1) {
        const save = button(SAVE_LABELS)
        if (save) {
          save.click()
          stage = 2
        }
        return
      }
      if (stage === 2) {
        // the refusal of the server is in the lines of the table: wait for the line it names
        if (!document.querySelector('.lf-le__row.is-error')) return
        const mode = document.querySelector<HTMLElement>('[data-testid="mode-form"]')
        if (mode) mode.click()
        stage = 3
        return
      }
      const row = document.querySelectorAll<HTMLElement>('[data-testid="line-saved-row"]')[0]
      if (row) {
        row.click()
        window.clearInterval(id)
        release()
      }
    }, 150)
    return () => {
      window.clearInterval(id)
      release()
    }
  }, [])
  return children
}

/** REQ-970: the open list of a record cell (a shot cannot click): Edit first, then the cell is focused. */
const cellPicker = (name: string, field: string, term?: string) =>
  view(name, 'kc-draft', (e) => (
    <OpenCellPicker field={field} term={term}>
      <ClickButton labels={EDIT_LABELS}>{e}</ClickButton>
    </OpenCellPicker>
  ))

/** T-5640: the issue of a document with too many lines is refused; the shot clicks Issue and the confirm button. */
const refusedIssueRoutes: FixtureRoute[] = [
  {
    match: (path, method) => path.endsWith('/kc-draft/issue') && method === 'POST',
    reply: () => ({ status: 422, body: { title: 'Unprocessable', reason: 'too_many_lines_to_post' } }),
  },
  ...routes,
]

export const assetsKindChangeScreens: HarnessScreen[] = [
  cellPicker('asset-document-kc-picker', 'assetOrgUnit'),
  cellPicker('asset-document-kc-picker-person', 'actualUser'),
  creating('asset-document-kc-new'),
  creating('asset-document-kc-errors', (e) => <ClickButton labels={SAVE_LABELS}>{e}</ClickButton>),
  view('asset-document-kc-draft', 'kc-draft'),
  // T-5604: the screen of the kind-change document in edit is named after the document it shows, so
  // the capture of it carries the words of the surface (the state table names the capture of a row by
  // the words of the file name: a capture named `asset-document-kc-edit` would not be picked for the
  // rows of the kind-change lines editor).
  view('asset-document-kind-change-edit', 'kc-draft', (e) => <ClickButton labels={EDIT_LABELS}>{e}</ClickButton>),
  // REQ-761: the form with the fixed line open (its quantity is 1 and read-only).
  view('asset-document-kind-change-line', 'kc-draft', (e) => (
    <ClickButton labels={EDIT_LABELS}>
      <OpenLine line={2}>{e}</OpenLine>
    </ClickButton>
  )),
  // REQ-761: the save refused with the missing stock of the place; the refusal is at the line.
  {
    name: 'asset-document-kc-insufficient',
    routes: routesRefused,
    initialPath: '/kc-draft',
    routePattern: '/:id',
    render: () => withAuth(<RefusedLine><DocumentPage /></RefusedLine>),
  },
  view('asset-document-kc-issued', 'kc-issued'),
  view('asset-document-kc-posted', 'kc-posted'),
  // REQ-761: the reverse of a change of kind is open (the pair reversal landed), and its dialog says what it does.
  view('asset-document-kc-reverse-dialog', 'kc-posted', (e) => <OpenReverse>{e}</OpenReverse>),
  view('asset-document-kc-reversed', 'kc-reversed'),
  view('asset-document-kc-empty-lines', 'kc-empty'),
  { ...view('asset-document-kc-issue-too-long', 'kc-draft', (e) => <ClickIssueTwice>{e}</ClickIssueTwice>), routes: refusedIssueRoutes },
]
