/** Harness fixtures of the asset count order screens (T-1933 / REQ-822 K7a). Invented data only. Own file (one registry
 *  line): sibling style tasks all edit the registry. One screen name per state, so shots do not overwrite each other. */
import { useEffect, type ReactElement } from 'react'
import { AuthContext, type AuthContextValue } from '@/auth/AuthContext'
import { holdHarnessReady } from '../fixtureFetch'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import { OpenPicker } from './assetsPickerOpen'
import AssetCountsPage from '@/modules/assets/counts/AssetCountsPage'
import type { EntityRecord, UserSession } from '@/types/api'
import type { FixtureRoute, HarnessScreen } from '../types'

const rec = (id: string, type: string, fields: Record<string, unknown>): EntityRecord => ({
  record_id: id,
  entity_type: type,
  field_values: { active: true, ...fields },
  deleted: false,
  entity_def_version: '1',
  last_event_global_seq: 1,
})

const MASTERS: Record<string, EntityRecord[]> = {
  org_unit: [
    rec('u1', 'org_unit', { code: 'WH', name: 'Warehouse team' }),
    rec('u2', 'org_unit', { code: 'IT', name: 'IT department', parent: 'u1' }),
  ],
  location_node: [
    rec('l1', 'location_node', { code: 'R-12', name: 'Almaty central warehouse' }),
    rec('l2', 'location_node', { code: 'R-14', name: 'Office floor 2' }),
  ],
  org_employee: [
    rec('e1', 'org_employee', { code: 'E-014', full_name: 'Aigerim Sarsenova' }),
    rec('e2', 'org_employee', { code: 'E-027', full_name: 'Marat Kenzhebekov' }),
    rec('e3', 'org_employee', { full_name: 'Dana Serikbayeva' }),
  ],
  assets_card: [rec('ac1', 'assets_card', { inventory_number: 'FA-9001', name: 'Hand cart', kind: 'intangible' })],
}

const base = {
  org_unit_id: 'u1',
  planned_start: '2026-11-16T04:00:00Z',
  planned_end: '2026-11-17T04:00:00Z',
  chair_employee_id: 'e1',
  member_employee_ids: ['e2', 'e3'],
  location_ids: ['l1', 'l2'],
  note: 'Year-end count of the warehouse and the office floor',
  freeze_locations: false,
  freeze_state: 'none',
}
const ORDERS: Record<string, Record<string, unknown>> = {
  'c-draft': { id: 'c-draft', ...base, kinds: ['fixed', 'low_value'], status: 'draft', number: null },
  'c-ordered': {
    id: 'c-ordered', ...base, kinds: ['fixed'], status: 'ordered', number: 'ACN-2026-000004', issued_at: '2026-11-12T08:00:00Z',
    freeze_locations: true, freeze_state: 'active', freeze_until: '2026-11-17T04:00:00Z',
  },
  'c-counting': { id: 'c-counting', ...base, kinds: ['fixed', 'low_value', 'intangible'], status: 'counting', number: 'ACN-2026-000003', issued_at: '2026-11-10T08:00:00Z', location_ids: [] },
  'c-counted': {
    id: 'c-counted', ...base, kinds: ['fixed', 'low_value'], status: 'counted', number: 'ACN-2026-000005', issued_at: '2026-11-10T08:00:00Z',
    cut_off_at: '2026-11-16T05:00:00Z', sheet_document_id: 'sd1',
  },
  'c-cancelled': { id: 'c-cancelled', ...base, kinds: ['intangible'], status: 'cancelled', number: 'ACN-2026-000002', issued_at: '2026-11-05T08:00:00Z', cancelled_at: '2026-11-06T08:00:00Z' },
  'c-sheet-signed': {
    id: 'c-sheet-signed', ...base, kinds: ['fixed', 'low_value'], status: 'sheet_signed', number: 'ACN-2026-000006',
    issued_at: '2026-11-10T08:00:00Z', cut_off_at: '2026-11-16T05:00:00Z', sheet_document_id: 'sd1', sheet_number: 'ACN-2026-000006',
  },
  'c-signed': {
    id: 'c-signed', ...base, kinds: ['fixed', 'low_value'], status: 'signed', number: 'ACN-2026-000006',
    issued_at: '2026-11-10T08:00:00Z', cut_off_at: '2026-11-16T05:00:00Z', sheet_document_id: 'sd1', sheet_number: 'ACN-2026-000006',
    result_document_id: 'rd1', result_number: 'ACN-2026-000007', signed_at: '2026-11-20T09:00:00Z',
  },
}
const ROWS = Object.values(ORDERS).filter((o) => o['id'] !== 'c-counted' && o['id'] !== 'c-sheet-signed' && o['id'] !== 'c-signed')

/** K7b: the lines of the sheet: not counted, found, not found, a low-value line, a surplus. */
const line = (line_no: number, name: string, over: Record<string, unknown> = {}) => ({
  line_no, kind: 'book', asset_id: `a${line_no}`, asset_kind: 'fixed', inventory_number: `FA-000${line_no}`, name, description: null,
  book_location_id: 'l1', book_material_responsible_id: 'e2', book_actual_user_id: null, book_quantity: '1', counted_quantity: null,
  observed_location_id: null, observed_material_responsible_id: null, observed_actual_user_id: null, condition: null,
  ...over,
})
const LINES = [
  line(1, 'Delivery van GAZelle, long wheelbase, refrigerated body'),
  line(2, 'Laptop', { counted_quantity: '1', observed_location_id: 'l2', condition: 'damaged' }),
  line(3, 'Forklift', { counted_quantity: '0' }),
  line(4, 'Office chair', { asset_kind: 'low_value', book_quantity: '12', counted_quantity: '11' }),
  line(5, 'Projector', { kind: 'surplus', book_location_id: null, book_material_responsible_id: null, book_quantity: '0', counted_quantity: '1', observed_location_id: 'l2' }),
]
const DONE_LINES = LINES.map((l) => (l.counted_quantity === null ? { ...l, counted_quantity: '1' } : l))
const ENTRIES = [
  { entry_no: 1, line_no: null, action: 'recorded', method: 'scan', scanned_text: 'R-12', scan_outcome: 'location_set', location_id: 'l1', entered_by: 'harness-user', entered_by_employee_id: 'e1', entered_at: '2026-11-16T05:10:00Z' },
  { entry_no: 2, line_no: 2, action: 'recorded', method: 'typed', scanned_text: null, scan_outcome: null, location_id: null, entered_by: 'harness-user', entered_by_employee_id: 'e3', entered_at: '2026-11-16T05:14:00Z' },
]

/** The scan answer of the fixture follows the scanned text. */
function scanReply(body: unknown): { status: number; body: unknown } {
  const text = String((body as { text?: unknown } | null)?.text ?? '')
  const ok = (outcome: string, n: number | null, extra: Record<string, unknown> = {}) => ({
    status: 200,
    body: { outcome, scanned_text: text, location_id: 'l1', location_code: null, location_name: null, line: n === null ? null : LINES[n - 1], ...extra },
  })
  if (text === 'R-12') return ok('location_set', null, { location_name: 'Almaty central warehouse' })
  if (text === 'FA-0001') return ok('counted', 1)
  if (text === 'FA-0002') return ok('already_counted', 2)
  if (text === 'FA-0005') return ok('surplus_added', 5)
  if (text === 'NO-ANSWER') return { status: 502, body: {} }
  return { status: 422, body: { error: 'unprocessable', reason: 'unknown_code' } }
}

type Variant = 'default' | 'empty' | 'off' | 'refuse-cancel' | 'no-lines' | 'lines-error' | 'refuse-open' | 'refuse-close' | 'counting'
  | 'found-noanswer' | 'found-cardgone' | 'result' | 'result-empty' | 'result-role-not-set-up' | 'result-not-in-role'
  | 'result-person' | 'result-signed' | 'result-refused'

/** K7c: the lines of the count result: a shortage, a place that differs, a surplus without a card. */
const resultLine = (line_no: number, over: Record<string, unknown> = {}) => ({
  line_no, difference: 'shortage', proposed_decision: 'writeoff', decision: 'writeoff', reason_text: null,
  decided_by: null, decided_at: null, asset_id: `a${line_no}`, asset_kind: 'fixed', inventory_number: `FA-000${line_no}`,
  name: `Asset ${line_no}`, description: null, book_quantity: '1', counted_quantity: '0', condition: null, quantity: '1',
  from: { org_unit_id: 'u1', location_id: 'l1', material_responsible_id: 'e2', actual_user_id: null },
  to: null, document_kind: null, document_id: null, document_state: null, ...over,
})
const RESULT_LINES = [
  resultLine(1, { name: 'Delivery van GAZelle, long wheelbase, refrigerated body' }),
  resultLine(2, {
    difference: 'location_mismatch', proposed_decision: 'handover', decision: 'handover', counted_quantity: '1',
    name: 'Laptop', to: { org_unit_id: 'u1', location_id: 'l2', material_responsible_id: 'e3', actual_user_id: null },
  }),
  // A surplus has no book side: the line shows the counted value only.
  resultLine(3, {
    difference: 'surplus_no_card', proposed_decision: 'no_register_change', decision: 'no_register_change',
    asset_id: null, inventory_number: null, name: null, description: 'Hand cart without a card', counted_quantity: '1',
    book_quantity: null, from: null,
  }),
]
/** The result read of the fixture: the signer role and the lines of the variant. */
function resultView(variant: Variant) {
  const signed = variant === 'result-signed'
  const signer = {
    name: variant === 'result-person' ? '' : 'accountant',
    configured: variant !== 'result-role-not-set-up',
    held: !['result-role-not-set-up', 'result-not-in-role', 'result-person'].includes(variant),
  }
  const lines = variant === 'result-empty' ? [] : signed
    ? RESULT_LINES.map((l, i) => (i === 0 ? { ...l, document_kind: 'writeoff', document_id: 'd1', document_state: 'draft' } : l))
    : RESULT_LINES
  return {
    count_id: 'c-sheet-signed',
    status: signed ? 'signed' : 'sheet_signed',
    sheet_document_id: 'sd1',
    sheet_number: 'ACN-2026-000006',
    signer_role: signer,
    result_document_id: signed ? 'rd1' : null,
    result_number: signed ? 'ACN-2026-000007' : null,
    signed_at: signed ? '2026-11-20T09:00:00Z' : null,
    signed_by: signed ? 'harness-user' : null,
    line_count: lines.length,
    too_large: false,
    lines,
  }
}

const reason = (code: string) => ({ status: 422, body: { error: 'unprocessable', reason: code } })

function sheetRoutes(variant: Variant): FixtureRoute[] {
  const at = (end: string) => (path: string, method: string) => method === 'GET' && path.startsWith('/api/v1/modules/assets/counts/') && path.endsWith(end)
  const post = (end: string) => (path: string, method: string) => method === 'POST' && path.endsWith(end)
  return [
    {
      match: at('/lines'),
      reply: (_s, path) =>
        variant === 'lines-error'
          ? { status: 500, body: { error: 'server_error' } }
          : { status: 200, body: { next_cursor: null, rows: variant === 'no-lines' ? [] : path.includes('c-counted') ? DONE_LINES : LINES } },
    },
    { match: at('/entries'), reply: () => ({ status: 200, body: { next_cursor: null, rows: variant === 'no-lines' ? [] : ENTRIES } }) },
    { match: post('/scan'), reply: (_s, _p, body) => scanReply(body) },
    // The add of a found item: no answer (the item may have been added) and a card that is gone.
    { match: post('/surplus-lines'), reply: () => (variant === 'found-noanswer'
      ? { status: 502, body: { error: 'server_error' } }
      : variant === 'found-cardgone'
        ? { status: 404, body: { error: 'not_found' } }
        : { status: 200, body: { ...LINES[4], line_no: 6 } }) },
    { match: post('/open'), reply: () => (variant === 'refuse-open' ? reason('count_not_due') : { status: 200, body: ORDERS['c-counting'] }) },
    { match: post('/close'), reply: () => reason('lines_not_counted') },
  ]
}

function routesOf(variant: Variant): FixtureRoute[] {
  return [
    ...sheetRoutes(variant),
    // K7c: the result of the count. The route stands before the plain count read, which would answer an order.
    {
      match: (path, method) => method === 'GET' && path.endsWith('/result'),
      reply: () => ({ status: 200, body: resultView(variant) }),
    },
    {
      match: (path, method) => method === 'POST' && path.endsWith('/result/sign'),
      reply: () =>
        variant === 'result-refused'
          ? { status: 422, body: { error: 'unprocessable', reason: 'field_required', line_no: 2 } }
          : { status: 200, body: resultView('result-signed') },
    },
    {
      match: (path, method) => path === '/api/v1/entities/query' && method === 'POST',
      reply: (_s, _p, body) => {
        const b = (body ?? {}) as { entity_type?: string; filters?: { field: string; value?: unknown }[] }
        const ids = b.filters?.find((f) => f.field === 'record_id')?.value
        let items = MASTERS[b.entity_type ?? ''] ?? []
        if (Array.isArray(ids)) items = items.filter((r) => ids.includes(r.record_id))
        return { status: 200, body: { items, next_cursor: null } }
      },
    },
    {
      match: (path, method) => path === '/api/v1/modules/assets/counts' && method === 'GET',
      reply: (state) =>
        variant === 'off'
          ? { status: 404, body: { error: 'not_found' } }
          : { status: 200, body: { next_cursor: null, rows: variant === 'empty' || state === 'empty' ? [] : ROWS } },
    },
    {
      match: (path, method) => path.startsWith('/api/v1/modules/assets/counts/') && method === 'GET',
      reply: (_s, path) => {
        const o = ORDERS[decodeURIComponent(path.split('/').pop() ?? '')]
        return o ? { status: 200, body: o } : { status: 404, body: { error: 'not_found' } }
      },
    },
    {
      match: (path, method) => path.endsWith('/cancel') && method === 'POST',
      reply: () =>
        variant === 'refuse-cancel'
          ? { status: 422, body: { error: 'unprocessable', reason: 'not_chair' } }
          : { status: 200, body: ORDERS['c-ordered'] },
    },
    { match: (path, method) => path.startsWith('/api/v1/modules/assets/counts') && method !== 'GET', reply: () => ({ status: 200, body: ORDERS['c-draft'] }) },
  ]
}

const AUTH = {
  session: {
    token: 'harness',
    tenant_id: 'harness-tenant',
    user_id: 'harness-user',
    display_name: 'Dana Serikbayeva',
  } as unknown as UserSession,
  isAuthenticated: true,
} as unknown as AuthContextValue
const accessWith = (...permissions: string[]) => ({
  status: 'ready' as const,
  info: { roles: [], platform_tenant: false, permissions, user_id: 'harness-user' },
})
const FULL = accessWith('AssetsRead', 'AssetsCountOrder', 'AssetsCountRecord')
const READ_ONLY = accessWith('AssetsRead')

function withAuth(page: ReactElement, access = FULL): ReactElement {
  return (
    <AuthContext.Provider value={AUTH}>
      <AccessStateProvider state={access}>
        <>
          {page}
        </>
      </AccessStateProvider>
    </AuthContext.Provider>
  )
}

/** Harness only: clicks the elements that match the selectors, one after the other, each once it exists (a shot cannot
 *  click). Polls fast, so a chain of two or three clicks is done before the shot's ready signal. */
function ClickSequence({ selectors, children }: { selectors: string[]; children: ReactElement }): ReactElement {
  useEffect(() => {
    let step = 0
    const id = window.setInterval(() => {
      const el = document.querySelector<HTMLElement>(selectors[step] ?? '')
      if (el) {
        el.click()
        step += 1
        if (step >= selectors.length) window.clearInterval(id)
      }
    }, 20)
    return () => window.clearInterval(id)
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [selectors.join('|')])
  return children
}

/** Harness only: types each text into the scan field and presses Enter, once the field exists. */
function ScanSequence({ texts, children }: { texts: string[]; children: ReactElement }): ReactElement {
  useEffect(() => {
    let step = 0
    const id = window.setInterval(() => {
      const input = document.querySelector<HTMLInputElement>('[data-testid="scan-input"]')
      if (!input) return
      Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value')?.set?.call(input, texts[step] ?? '')
      input.dispatchEvent(new Event('input', { bubbles: true }))
      window.setTimeout(() => input.dispatchEvent(new KeyboardEvent('keydown', { key: 'Enter', bubbles: true })), 5)
      step += 1
      if (step >= texts.length) window.clearInterval(id)
    }, 30)
    return () => window.clearInterval(id)
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [texts.join('|')])
  return children
}

/** Harness only: a form of the sheet is filled and sent: each step waits for its own control. */
type FormStep = { click: string } | { type: [string, string] } | { select: [string, string] }

function FormSequence({ steps, children }: { steps: FormStep[]; children: ReactElement }): ReactElement {
  useEffect(() => {
    let step = 0
    const id = window.setInterval(() => {
      const s = steps[step]
      if (!s) return
      if ('type' in s) {
        const input = document.querySelector<HTMLInputElement>(s.type[0])
        if (!input) return
        Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value')?.set?.call(input, s.type[1])
        input.dispatchEvent(new Event('input', { bubbles: true }))
        step += 1
        return
      }
      if ('select' in s) {
        const select = document.querySelector<HTMLSelectElement>(s.select[0])
        if (!select) return
        select.value = s.select[1]
        select.dispatchEvent(new Event('change', { bubbles: true }))
        step += 1
        return
      }
      const el = document.querySelector<HTMLElement>(s.click)
      if (el) {
        el.click()
        step += 1
      }
    }, 30)
    return () => window.clearInterval(id)
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [JSON.stringify(steps)])
  return children
}

/** The ready signal of the harness waits for the element the shot is of: a shot of the loading state is not a
 *  shot of the screen. */
function HoldReady({ until }: { until: string }) {
  useEffect(() => {
    const release = holdHarnessReady()
    let tries = 0
    const timer = window.setInterval(() => {
      tries += 1
      if (document.querySelector(until) || tries > 200) {
        window.clearInterval(timer)
        window.setTimeout(release, 300)
      }
    }, 20)
    return () => {
      window.clearInterval(timer)
      release()
    }
  }, [until])
  return null
}

const screen = (
  name: string,
  variant: Variant,
  opts: { id?: string; wrap?: (e: ReactElement) => ReactElement; access?: typeof FULL; wait?: string } = {},
): HarnessScreen => ({
  name,
  routes: routesOf(variant),
  ...(opts.id ? { initialPath: `/${opts.id}`, routePattern: '/:id' } : {}),
  render: () =>
    withAuth(
      <>
        {opts.wait && <HoldReady until={opts.wait} />}
        {(opts.wrap ?? ((e) => e))(<AssetCountsPage />)}
      </>,
      opts.access,
    ),
})

const click = (...selectors: string[]) => (e: ReactElement) => <ClickSequence selectors={selectors}>{e}</ClickSequence>

const scan = (...texts: string[]) => (e: ReactElement) => <ScanSequence texts={texts}>{e}</ScanSequence>
const fill = (...steps: FormStep[]) => (e: ReactElement) => <FormSequence steps={steps}>{e}</FormSequence>
const sheet = (name: string, variant: Variant, opts: Parameters<typeof screen>[2] = {}) => screen(`assets-sheet-${name}`, variant, { id: 'c-counting', ...opts })
/** The result screens wait for the panel of the result: the shot is of the loaded state. */
const result = (name: string, variant: Variant, opts: Parameters<typeof screen>[2] = {}) =>
  screen(`assets-result-${name}`, variant, { id: 'c-sheet-signed', wait: '[data-testid="count-result"]', ...opts })
const DIALOG_OK = '[role="dialog"] .lf-btn--primary'

/** K7b: the states of the count sheet. The harness frame (T-5426) is the real AppShell of the product with
 *  its side menu, so every screen of this list is shot in the real frame; a screen of its own shell would draw
 *  a second frame inside the first. */
const sheetScreens: HarnessScreen[] = [
  sheet('open-confirm', 'default', { id: 'c-ordered', wrap: click('[data-testid="count-open"]') }),
  sheet('open-refused', 'refuse-open', { id: 'c-ordered', wrap: click('[data-testid="count-open"]', DIALOG_OK) }),
  sheet('counting', 'counting'),
  sheet('differs', 'counting', { wrap: click('[data-testid="line-differs-1"]', '[data-testid="line-differs-2"]') }),
  sheet('scan-place', 'counting', { wrap: scan('R-12') }),
  sheet('scan-counted', 'counting', { wrap: scan('FA-0001') }),
  sheet('scan-already', 'counting', { wrap: scan('FA-0002') }),
  sheet('scan-surplus', 'counting', { wrap: scan('FA-0005') }),
  sheet('scan-unknown', 'counting', { wrap: scan('XYZ-1') }),
  sheet('scan-noanswer', 'counting', { wrap: scan('NO-ANSWER') }),
  sheet('found', 'counting', { wrap: click('[data-testid="found-show"]', '[data-testid="found-add"]') }),
  // The add of a found item with no answer from the server: the item may have been added.
  sheet('found-noanswer', 'found-noanswer', {
    wrap: fill(
      { click: '[data-testid="found-show"]' },
      { type: ['[data-testid="found-description"]', 'Hand cart'] },
      { type: ['[data-testid="found-quantity"]', '1'] },
      { click: '[data-testid="found-add"]' },
    ),
  }),
  // The add of a found item whose card the server cannot read any more. The card of the fixture is an intangible
  // one: no place is asked for, so the chain of the clicks is short enough for the capture.
  sheet('found-cardgone', 'found-cardgone', {
    wrap: fill(
      { click: '[data-testid="found-show"]' },
      { click: '[data-testid="found-card-input"]' },
      { click: '[data-testid="found-card-option-ac1"]' },
      { click: '[data-testid="found-add"]' },
    ),
  }),
  sheet('close-refused', 'refuse-close', { wrap: click('[data-testid="count-close"]', DIALOG_OK) }),
  sheet('empty', 'no-lines'),
  sheet('lines-error', 'lines-error'),
  sheet('readonly', 'counting', { access: READ_ONLY }),
  sheet('counted', 'default', { id: 'c-counted' }),
  sheet('print', 'default', { id: 'c-counted', wrap: click('[data-testid="count-print"]') }),
]

/** K7c: the states of the count result: the differences with their decisions, a decision with its reason, no
 *  difference at all, the signing role that is not set up, a person outside the role, and the signed result. */
const resultScreens: HarnessScreen[] = [
  result('decisions', 'result'),
  // The decision "no change in the register" with its reason: the reason is asked for and is filled in.
  result('reason', 'result', {
    wrap: fill(
      { select: ['[data-testid="result-choice-select-1"]', 'no_register_change'] },
      { type: ['[data-testid="result-reason-1"]', 'The van was lent to another branch'] },
    ),
  }),
  result('empty', 'result-empty'),
  result('role-not-set-up', 'result-role-not-set-up'),
  result('not-in-role', 'result-not-in-role'),
  result('person', 'result-person'),
  result('signed', 'result-signed', { id: 'c-signed' }),
  // The question before signing.
  result('question', 'result', {
    wait: '[role="dialog"]',
    wrap: click('[data-testid="result-sign-button"]'),
  }),
  // The signing the server refuses: the line is marked and every decision is kept.
  result('refused', 'result-refused', {
    wait: '[data-testid="result-sign-error"]',
    wrap: click('[data-testid="result-sign-button"]', '[role="dialog"] .lf-btn--primary'),
  }),
  // The decision that is changed and not saved: the signing stops and the line is marked.
  result('unsaved', 'result', {
    wait: '[data-testid="result-line-unsaved-1"]',
    wrap: fill(
      { select: ['[data-testid="result-choice-select-1"]', 'no_register_change'] },
      { click: '[data-testid="result-sign-button"]' },
    ),
  }),
]

export const assetsCountsScreens: HarnessScreen[] = [
  screen('assets-counts-list', 'default'),
  screen('assets-counts-empty', 'empty'),
  { name: 'assets-counts-loading', routes: routesOf('default').map((r) => (r.match('/api/v1/modules/assets/counts', 'GET') ? { ...r, pending: true } : r)), render: () => withAuth(<AssetCountsPage />) },
  { name: 'assets-counts-error', routes: routesOf('default').map((r) => (r.match('/api/v1/modules/assets/counts', 'GET') ? { ...r, reply: () => ({ status: 500, body: { error: 'server_error' } }) } : r)), render: () => withAuth(<AssetCountsPage />) },
  screen('assets-counts-off', 'off'),
  screen('assets-counts-picker-unit', 'default', { wrap: (e) => <OpenPicker testId="asset-count-field-org-unit" first='[data-testid="count-new"]'>{e}</OpenPicker> }),
  screen('assets-counts-picker-chair', 'default', { wrap: (e) => <OpenPicker testId="asset-count-field-chair" first='[data-testid="count-new"]'>{e}</OpenPicker> }),
  screen('assets-counts-picker-errors', 'default', { wait: '[data-testid="count-order-form"] .lf-error', wrap: click('[data-testid="count-new"]', '[data-testid="count-save"]') }),
  screen('assets-counts-new', 'default', { wrap: click('[data-testid="count-new"]') }),
  screen('assets-counts-invalid', 'default', { wrap: click('[data-testid="count-new"]', '[data-testid="count-save"]') }),
  screen('assets-counts-draft', 'default', { id: 'c-draft' }),
  screen('assets-counts-edit', 'default', { id: 'c-draft', wrap: click('[data-testid="count-edit"]') }),
  screen('assets-counts-ordered', 'default', { id: 'c-ordered' }),
  screen('assets-counts-confirm', 'refuse-cancel', {
    id: 'c-ordered',
    wrap: click('[data-testid="count-cancel"]', '[role="dialog"] .lf-btn--danger'),
  }),
  screen('assets-counts-readonly', 'default', { id: 'c-ordered', access: READ_ONLY }),
  ...sheetScreens,
  ...resultScreens,
]
