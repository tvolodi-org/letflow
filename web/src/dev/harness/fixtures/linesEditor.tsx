/** Harness fixtures of the lines editor (T-1448, state list of the design repo NOTES.md "Lines editor"). The REAL stock document
 *  screens with invented data: new draft (empty state), 1, 20 and 100 lines (the maximum), validation, read-only posted view of
 *  150 lines, no permission, line by line, and the scan, paste and import results reached by a script that fires the events on
 *  mount. The loading and error states belong to the component, so they render `LFLinesEditor` directly.
 *  REQ-775 AC6 adds the picture set of a 1000-line transfer: the editor and the view, each at the top and at the bottom of
 *  the virtual window (the rows in view of a document of 1000 lines). */
import { lazy, Suspense, useEffect, useState, type ReactElement } from 'react'
import { Route, Routes } from 'react-router-dom'
import { AuthContext, type AuthContextValue } from '@/auth/AuthContext'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import { DocLayout } from '@/components/ui/doc/DocLayout'
import { LFLinesEditor } from '@/components/ui/lines/LFLinesEditor'
import { BrandingProvider } from '@/theming/BrandingProvider'
import { LayoutPrefsProvider } from '@/hooks/useLayoutPrefs'
import DocumentNewPage from '@/modules/stock/documents/DocumentNewPage'
import DocumentPage from '@/modules/stock/documents/DocumentPage'
import { LinesEditor } from '@/modules/stock/documents/LinesEditor'
import { StockIntlProvider } from '@/modules/stock/StockIntlProvider'
import { holdHarnessReady } from '../fixtureFetch'
import type { LineForm } from '@/modules/stock/documents/documentsModel'
import type { EntityRecord, UserSession } from '@/types/api'
import type { FixtureRoute, HarnessScreen } from '../types'
import { ACCESS, AUTH, EDIT_LABELS, OpenInEdit, SAVE_LABELS, withAuth } from './stockDocuments'

// Lazy: the real shell reads `window` at import (the node-environment harness tests import the registry).
const AppShell = lazy(() => import('@/components/layout/AppShell').then((m) => ({ default: m.AppShell })))

const rec = (id: string, type: string, fields: Record<string, unknown>): EntityRecord => ({
  record_id: id,
  entity_type: type,
  field_values: { active: true, ...fields },
  deleted: false,
  entity_def_version: '1',
  last_event_global_seq: 1,
})

const ITEMS: [string, string, string][] = [
  ['GATEA-M-2611', 'Milk 2.5% 1 l', 'none'],
  ['GATEA-B-0042', 'Wheat bread, sliced', 'lot'],
  ['GATEA-F-0100', 'Flour, premium grade, 50 kg sack', 'lot'],
  ['GATEA-S-0007', 'Sugar, granulated, 1 kg', 'none'],
  ['GATEA-T-0311', 'Black tea, 100 bags', 'none'],
]
const MASTERS: Record<string, EntityRecord[]> = {
  catalog_item: ITEMS.map(([code, name, policy], i) => rec(`i${i}`, 'catalog_item', { code, name, base_uom_id: 'm1', tracking_policy: policy, barcode: `46000${i}` })),
  location_node: [
    rec('l1', 'location_node', { code: 'WH-1', name: 'Central warehouse' }),
    rec('l2', 'location_node', { code: 'WH-2', name: 'Trading warehouse' }),
  ],
  org_unit: [
    rec('u1', 'org_unit', { code: 'GATEA', name: 'Gatea bakery' }),
    rec('u2', 'org_unit', { code: 'GATEA-TR', name: 'Gatea trading' }),
  ],
  org_employee: [
    rec('e1', 'org_employee', { code: 'E-1', full_name: 'Aigerim Sarsenova' }),
    rec('e2', 'org_employee', { code: 'E-2', full_name: 'Daniyar Kassenov' }),
  ],
  catalog_lot: [rec('t1', 'catalog_lot', { code: 'LOT-2026-001', item_id: 'i1' })],
  catalog_uom: [rec('m1', 'catalog_uom', { name: 'pcs' })],
}

const mkLines = (n: number) =>
  Array.from({ length: n }, (_, i) => ({
    line_id: `g${i}`,
    line_no: i + 1,
    catalog_item_id: `i${i % ITEMS.length}`,
    catalog_uom_id: 'm1',
    catalog_lot_id: null,
    quantity: `${1 + (i % 9)}.000`,
    unit_price: `${100 + i}.00`,
    line_value: `${(1 + (i % 9)) * (100 + i)}.00`,
  }))
const doc = (id: string, n: number, over: Record<string, unknown> = {}) => ({
  id,
  kind: 'receipt',
  state: 'draft',
  number: null,
  header_id: 'h1',
  org_unit_id: 'u1',
  location_id: 'l1',
  responsible_id: 'e1',
  counterparty_id: null,
  event_time: '2026-11-03T09:15:00Z',
  note: null,
  lines: mkLines(n),
  posted_at: null,
  posted_by: null,
  entry_id: null,
  reversed_at: null,
  reversed_by: null,
  posting_check: null,
  ...over,
})
const DOCS: Record<string, Record<string, unknown>> = {
  'lines-1': doc('lines-1', 1),
  'lines-20': doc('lines-20', 20),
  'lines-100': doc('lines-100', 100),
  'lines-150': doc('lines-150', 150),
  'lines-1000': doc('lines-1000', 1000),
  // REQ-775 AC6: the 1000-line transfer of the picture set. A transfer has two sides (REQ-721/723): the
  // document's own department is the "from" side, the "to" side names its own department, place and man.
  'lines-transfer-1000': doc('lines-transfer-1000', 1000, {
    kind: 'transfer',
    from_location_id: 'l1',
    from_responsible_id: 'e1',
    to_org_unit_id: 'u2',
    to_location_id: 'l2',
    to_responsible_id: 'e2',
  }),
  'lines-posted-150': doc('lines-posted-150', 150, { state: 'posted', number: 'RC-000150', posted_at: '2026-11-03T10:00:00Z' }),
  'lines-bad': doc('lines-bad', 3, {
    lines: mkLines(3).map((l, i) => (i === 1 ? { ...l, quantity: '0' } : i === 2 ? { ...l, catalog_item_id: '' } : l)),
  }),
}

const routes: FixtureRoute[] = [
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
    match: (path, method) => path.startsWith('/api/v1/modules/stock/documents/') && method === 'GET',
    reply: (_s, path) => {
      const found = DOCS[decodeURIComponent(path.split('/').pop() ?? '')]
      return found ? { status: 200, body: found } : { status: 404, body: { error: 'not_found' } }
    },
  },
  {
    // REQ-775 AC4: the save of the 1000-line draft is refused at a far line (the server names it with `line_no`),
    // so the editor has to bring that line into view. Only this document is refused; the other screens do not save.
    match: (path, method) => path === '/api/v1/modules/stock/documents/lines-1000' && method === 'PUT',
    reply: () => ({ status: 422, body: { reason: 'quantity_invalid', field: 'quantity', line_no: 735 } }),
  },
]

const STORAGE = 'lf.linesMode.stock-documents.lines'
/** Harness only: the remembered mode is read at mount from localStorage. */
function mode(m: 'grid' | 'form'): void {
  try {
    localStorage.setItem(STORAGE, m)
  } catch {
    /* no storage in this browser profile: the default (grid) shows */
  }
}

/** Harness only: runs `step` every 60 ms until it returns true (bounded to 6 s). */
function Script({ step, children }: { step: () => boolean; children: ReactElement }): ReactElement {
  useEffect(() => {
    const started = Date.now()
    const id = window.setInterval(() => {
      if (Date.now() - started > 6000 || step()) window.clearInterval(id)
    }, 60)
    return () => window.clearInterval(id)
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [])
  return children
}
const button = (labels: string[]) => Array.from(document.querySelectorAll('button')).find((b) => labels.includes(b.textContent?.trim() ?? ''))
/** The cap of the wait of a screen of the picture set: the safety net of a screen that never settles.
 *  It is long enough for the screen on a loaded host: the render of the 1000 lines of the document (a
 *  phone draws the whole list as cards of the page) starves the timers of the screen, and a poll of the
 *  screen can come seconds late - a short cap gave the screen up before it had scrolled, and the picture
 *  was then of the top of the document. The browser is not bound by it: the gate of the dev server
 *  releases the load event of the page after 10 s (vite.config.ts, harnessGatePlugin). */
const SETTLE_CAP_MS = 30000
/** The polls the screen gets before the cap can end it: a screen whose first poll comes late (the timers
 *  of the screen are starved by the render of the 1000 lines of the document) has to work at least a few
 *  times, else it gives up before it has scrolled and the picture is of the top of the document. */
const SETTLE_MIN_POLLS = 3
/** REQ-775 AC6: a screen of the picture set drives itself (it scrolls to the window of the rows), so it holds
 *  the ready signal of the harness until the scroll has settled: the picture is taken of the visible window
 *  after the scroll, not of the page from its origin. */
function Scrolled({ step, release: releaseEarly, children }: { step: () => boolean; release?: () => void; children: ReactElement }): ReactElement {
  useEffect(() => {
    const release = holdHarnessReady()
    const started = Date.now()
    let polls = 0
    const id = window.setInterval(() => {
      polls += 1
      const settled = step()
      if (settled || (polls >= SETTLE_MIN_POLLS && Date.now() - started > SETTLE_CAP_MS)) {
        window.clearInterval(id)
        // a moment, so the page has drawn the rows of that end before the picture is taken
        window.setTimeout(() => {
          release()
          releaseEarly?.()
        }, 500)
      }
    }, 60)
    return () => {
      window.clearInterval(id)
      release()
      releaseEarly?.()
    }
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [])
  return children
}
const setValue = (el: HTMLInputElement, v: string) => {
  Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value')?.set?.call(el, v)
  el.dispatchEvent(new Event('input', { bubbles: true }))
}
const ADD = ['Add line', 'Добавить строку', 'Жол қосу']
const SAVE_NEXT = ['Save and add next', 'Сохранить и добавить следующую', 'Сақтап, келесіні қосу']

/** Edit mode of a draft, then `after` once the rows are drawn. */
const editThen = (after: () => boolean) => {
  let opened = false
  return () => {
    if (!opened) {
      const edit = button(EDIT_LABELS)
      if (edit) {
        edit.click()
        opened = true
      }
      return false
    }
    const done = after()
    // The lines card sits under the header card when the list column is shown: bring it to the top of the window.
    if (done) document.querySelector('.lf-doc__lines')?.scrollIntoView({ block: 'start' })
    return done
  }
}
const pasteInto = (text: string) => {
  const qty = document.querySelector<HTMLInputElement>('[data-testid="line-editor-row"] input')
  if (!qty) return false
  const dt = new DataTransfer()
  dt.setData('text', text)
  const ev = new ClipboardEvent('paste', { bubbles: true, cancelable: true })
  Object.defineProperty(ev, 'clipboardData', { value: dt })
  qty.dispatchEvent(ev)
  return true
}
const scan = (code: string) => {
  const input = document.querySelector<HTMLInputElement>('.lf-le__scanf input')
  if (!input) return false
  // The item catalog is loaded once a row shows an item code (a scan before that answers "not found").
  const loaded = Array.from(document.querySelectorAll<HTMLInputElement>('[data-testid="line-editor-row"] input')).some((i) => i.value.startsWith('GATEA'))
  if (!loaded && document.querySelector('[data-testid="line-editor-row"]')) return false
  setValue(input, code)
  input.dispatchEvent(new KeyboardEvent('keydown', { key: 'Enter', bubbles: true }))
  return true
}

/** Scans the barcode again every 700 ms for 8 s, so the row flash (1.5 s by design) is on in the shot whenever it is taken. */
const holdScan = (code: string) => {
  const started = Date.now()
  let first = true
  let last = 0
  return () => {
    if (Date.now() - started > 8000) return true
    if (first || Date.now() - last > 700) {
      if (!scan(code)) return false
      first = false
      last = Date.now()
    }
    return false
  }
}
/** Scrolls the lines panel to `at` (0..1) of its height, so the sticky header and totals show over rows from the middle. */
const scrollLines = (at: number) => {
  const el = document.querySelector<HTMLElement>('[data-testid="lines-scroll"]')
  if (!el || !document.querySelector('[data-testid="line-editor-row"]')) return false
  el.scrollTop = el.scrollHeight * at
  return true
}
const LAST_LINE = '1000' // the document of the picture set has 1000 lines
const FIRST_LINE = '1'
/** The ready signal of the harness is held from the moment the screen is CREATED, not from its mount: the
 *  harness watches for the quiet from its first render, and a screen that drives itself (it scrolls to the
 *  window of the rows) has to hold the signal before that watch begins, else the picture is taken of the
 *  screen before it has settled. The hold is released when the screen has settled. */
const readyHolds = new Map<string, () => void>()
const holdReady = (name: string): (() => void) => {
  const held = readyHolds.get(name)
  if (held) return held
  const release = holdHarnessReady()
  const done = () => {
    release()
    readyHolds.delete(name)
  }
  readyHolds.set(name, done)
  return done
}
/** How long the scroll of the page must hold before the picture is taken: the browser scrolls the page
 *  again when the editor takes the focus, and the scroll is put back. The wait is a TIME and not a number
 *  of polls: the render of a document of 1000 lines (a phone draws the whole list as cards of the page)
 *  starves the timers of the screen - a poll of the screen can come seconds late on a loaded host - and a
 *  count of polls would settle the screen before the scroll has held. */
const SETTLED_MS = 900
/** The number of a row of the document (the number of the line, 1..1000), read from the cell of the index. */
const numberOfRow = (row: Element | undefined): string | undefined =>
  row?.querySelector('td.is-idx')?.textContent?.trim()
/** The element that scrolls on this screen: the page itself (a phone draws the whole list as cards of the page). */
const pageScroller = (): HTMLElement => (document.scrollingElement as HTMLElement | null) ?? document.documentElement
/** The phone of the design system (T-5428, the rule of the product itself): under 640 px the lines are
 *  cards of the page, the panel of the rows has no scroll bar of its own and the page scrolls. */
const isPhone = (): boolean =>
  typeof window.matchMedia === 'function'
    ? window.matchMedia('(max-width: 640px)').matches
    : window.innerWidth > 0 && window.innerWidth <= 640
/** REQ-775 AC6: the window of the rows of the document at `at` (0 = the top of the virtual window, 1 = the
 *  bottom of the last line).
 *
 *  At a wide window the rows live in a panel that holds the virtual window of the rows: the panel scrolls
 *  inside itself, to its top or to its end, and only the rows that are in view are mounted. The page is NOT
 *  scrolled there: the window of the rows is shot in a taller window of the browser, so the whole of the panel
 *  stands in the picture (with the last line of the document) and the shell of the product stands as it is.
 *
 *  On a phone (T-5428) the panel has no scroll bar of its own (the whole list is drawn as cards of the
 *  page) and the page scrolls: there the page goes to the lines of the document (the top state, so the
 *  picture shows the lines and not the header of the document alone) or to its end (the bottom state, so
 *  the last line of the document stands in the picture).
 *
 *  The scroll is repeated until the window has settled - the row of the first line of the document is mounted
 *  at the top, the row of the last line at the bottom - so the picture is taken of the settled window and not
 *  of the rows that were in view before. The wait is bounded by the cap of `Scrolled`. */
const scrollWindow = (at: number) => {
  let heldSince = 0
  return () => {
    const first = document.querySelector<HTMLElement>('[data-testid="line-saved-row"], [data-testid="line-row"], [data-testid="line-editor-row"]')
    if (!first) return false
    const panel = first.closest<HTMLElement>('[data-testid="lines-saved"], [data-testid="lines-scroll"]')
    if (!panel) return false
    const rows = panel.querySelectorAll<HTMLElement>('[data-testid="line-saved-row"], [data-testid="line-row"], [data-testid="line-editor-row"]')
    if (rows.length === 0) return false
    if (!isPhone()) {
      // the panel holds the virtual window of the rows: it scrolls inside itself
      panel.scrollTop = at === 0 ? 0 : panel.scrollHeight
      // the rows of that end are drawn again after the panel has been scrolled: wait for the row of the
      // first line of the document at the top, for the row of the last line at the bottom
      const reached = at === 0 ? numberOfRow(rows[0]) === FIRST_LINE : numberOfRow(rows[rows.length - 1]) === LAST_LINE
      return reached
    }
    // a phone (T-5428): the lines are cards of the page, the panel of the rows has no scroll bar of its
    // own and the page scrolls
    const page = pageScroller()
    let want = 0
    if (at === 0) {
      const lines = document.querySelector<HTMLElement>('.lf-le__saved')
      if (!lines) return false
      want = Math.max(0, lines.getBoundingClientRect().top + page.scrollTop - 8)
    } else {
      want = page.scrollHeight
    }
    page.scrollTop = want
    // the browser scrolls the page again when the editor takes the focus: the scroll is put back and the
    // picture is taken only when it holds for a moment
    const ok = Math.abs(page.scrollTop - (at === 0 ? want : page.scrollHeight - page.clientHeight)) <= 2
    const now = Date.now()
    if (!ok) heldSince = 0
    else if (heldSince === 0) heldSince = now
    return now - heldSince >= SETTLED_MS
  }
}
/** REQ-775 AC6: the editor of the document (the draft in edit mode) with the rows at `at`. */
const editorWindow = (at: number) => {
  let opened = false
  const scroll = scrollWindow(at)
  return () => {
    if (!opened) {
      const edit = button(EDIT_LABELS)
      if (!edit) return false
      edit.click()
      opened = true
      return false
    }
    return scroll()
  }
}
const searchFor = (q: string) => {
  const input = document.querySelector<HTMLInputElement>('.lf-le__searchf input')
  if (!input) return false
  setValue(input, q)
  return true
}

/** Edits the draft, saves it (the fixture refuses at line 735) and waits until the refused line is in view. */
const editSaveThen = (after: () => boolean) => {
  let stage = 0
  return () => {
    if (stage === 0) {
      const edit = button(EDIT_LABELS)
      if (!edit) return false
      edit.click()
      stage = 1
      // The edit is drawn in the same tick: the save is clicked right away, so the state of the shot (the
      // refused line in view) stands long before the picture is taken.
    }
    if (stage === 1) {
      const save = button(SAVE_LABELS)
      if (!save) return false
      save.click()
      stage = 2
      return false
    }
    // The page scrolls to the refused field by itself (the editor does it): the harness scrolls nothing.
    return after()
  }
}
/** The refused field is in view and has the focus: the form of the line by line mode (the lines card of the
 *  document is narrower than the grid needs) or the cell of the grid. */
const refusedFieldFocused = (no: number) => {
  const field = document.querySelector<HTMLElement>('.lf-le__form [data-le-col="quantity"]')
  const ctl = field?.querySelector<HTMLElement>('input, select, textarea, button')
  if (ctl && document.activeElement === ctl) return true
  const row = Array.from(document.querySelectorAll<HTMLElement>('[data-testid="line-editor-row"]')).find(
    (r) => r.querySelector('td.is-idx')?.textContent === String(no),
  )
  const cell = row?.querySelector<HTMLElement>('td[data-col="quantity"] input')
  return !!cell && document.activeElement === cell
}

function Direct({ state }: { state: 'loading' | 'error' | 'noperm' }): ReactElement {
  const [m, setM] = useState<'grid' | 'form'>('grid')
  return withAuth(
    <section className="lf-card lf-doc__lines" style={{ height: 420, width: '100%' }}>
      <LFLinesEditor<{ a: string }>
        screenId="lines-direct"
        lines={[{ a: '' }]}
        onChange={() => undefined}
        columns={[{ key: 'a', label: 'Item', view: (l) => l.a }]}
        blank={() => ({ a: '' })}
        duplicate={(l) => l}
        isBlank={() => true}
        max={1000}
        mode={m}
        onModeChange={setM}
        state={state === 'noperm' ? 'ready' : state}
        noPermission={state === 'noperm'}
        searchText={(l) => l.a}
      />
    </section>,
  )
}

/** The empty document with the import entry (a saved opening draft with no lines yet). */
function EmptyImportDemo(): ReactElement {
  const [m, setM] = useState<'grid' | 'form'>('grid')
  const [lines, setLines] = useState<{ a: string }[]>([{ a: '' }])
  return withAuth(
    <section className="lf-card lf-doc__lines" style={{ height: 420, width: '100%' }}>
      <LFLinesEditor<{ a: string }>
        screenId="lines-empty-import"
        lines={lines}
        onChange={setLines}
        columns={[{ key: 'a', label: 'Item', view: (l) => l.a }]}
        blank={() => ({ a: '' })}
        duplicate={(l) => l}
        isBlank={(l) => l.a === ''}
        max={1000}
        mode={m}
        onModeChange={setM}
        searchText={(l) => l.a}
        onImport={() => undefined}
      />
    </section>,
  )
}

/** The lines of the 20-line draft, in the shape the editor of the stock document takes. */
const CARD_LINES: LineForm[] = Array.from({ length: 20 }, (_, i) => ({
  itemId: `i${i % ITEMS.length}`,
  uomId: 'm1',
  lotId: '',
  quantity: `${1 + (i % 9)}.000`,
  unitPrice: `${100 + i}.00`,
  lineValue: `${((1 + (i % 9)) * (100 + i)).toFixed(2)}`,
  locationId: '',
  responsibleId: '',
  receivedOn: '',
  externalRefSystem: '',
  externalRefId: '',
}))

/** T-5470: the lines card of a stock draft alone, without the header form of the document above it.
 *  A shot of the browser takes the page from the top - it cannot scroll the window - so on a phone
 *  the lines of the draft would stay below the fold of the header form. Here the lines are the
 *  window, which is what a phone shows once the user has scrolled down to them.
 *
 *  The card stands in the lines panel of the document layout (the grid the product gives it): the
 *  panel takes the width of the column, so the editor draws its narrow layout on a phone. Without
 *  the grid the card would take the width of its own content - the two columns of the line form -
 *  and the panel would be cut at the edge of the screen. The list and the header of the document
 *  are empty here: the picture is the lines alone.
 *
 *  The grid is the document layout of the platform (`DocLayout`, the component that owns the
 *  `lf-doc` class - a screen must not write the shell class itself, the guard of
 *  `web/tests/guards/forbidlist.ts` says so). The card stands in the lines pane: the third row of
 *  the grid, over the whole width of the column (the list and the header of the document are empty
 *  in this showcase). */
function LinesCards({ open = false }: { open?: boolean }): ReactElement {
  const [lines, setLines] = useState<LineForm[]>(CARD_LINES)
  const card = (
    <DocLayout detailOpen>
      <div style={{ gridColumn: '1 / -1', gridRow: '3 / 4' }}>
        <StockIntlProvider>
          <LinesEditor kind="receipt" lines={lines} errors={{}} onChange={setLines} />
        </StockIntlProvider>
      </div>
    </DocLayout>
  )
  if (!open) return withAuth(card)
  return withAuth(
    <Script step={() => {
      const add = button(ADD)
      if (!add) return false
      add.click()
      return true
    }}>
      {card}
    </Script>,
  )
}

/** The persona of the frame around a showcase: the same one the harness frame draws (the frame of the
 *  product is a signed-in tenant administrator). */
const SHELL_SESSION = {
  session: {
    token: 'harness',
    tenant_id: 'harness-tenant',
    display_name: 'Aigerim Sarsenova',
    tenant_slug: 'demo',
    tenant_display_name: 'Demo Holding',
    tenant_type: 'production',
  } as unknown as UserSession,
  isAuthenticated: true,
  isLoading: false,
  loginSource: null,
  login: async () => undefined,
  logout: () => undefined,
  setSession: () => undefined,
  switchTenant: async () => 'ok',
  switchingToTenantSlug: null,
} as unknown as AuthContextValue

/** T-5470: the real frame of the product around the showcase. The screen mounts AppShell itself
 *  (`frame: 'own'`), so a shot shows what a user sees: the top bar of the shell and the column of
 *  the page the lines stand in. A harness screen is drawn inside the real frame unless the real
 *  page has none (the public pages) or the showcase draws its own chrome - the guard of
 *  `web/src/dev/harness/__tests__/harnessFrame.test.tsx` refuses any other screen without a frame. */
function inShell(page: ReactElement): ReactElement {
  return (
    <AuthContext.Provider value={SHELL_SESSION}>
      <BrandingProvider>
        <AccessStateProvider state={ACCESS}>
          <LayoutPrefsProvider>
            <Suspense fallback={null}>
              <Routes>
                <Route element={<AppShell />}>
                  <Route path="/*" element={page} />
                </Route>
              </Routes>
            </Suspense>
          </LayoutPrefsProvider>
        </AccessStateProvider>
      </BrandingProvider>
    </AuthContext.Provider>
  )
}

type Demo = { a: string; q: string }
/** The import result, rendered on the component itself: the stock document screen ships no Import entry (the button is
 *  hidden by the owner's decision of the Gate B rework), so the design state is shown with a caller that does. */
function ImportDemo({ server }: { server?: boolean }): ReactElement {
  const [m, setM] = useState<'grid' | 'form'>('grid')
  const [lines, setLines] = useState<Demo[]>([{ a: 'GATEA-M-2611 – Milk 2.5% 1 l', q: '4' }])
  return withAuth(
    <Script step={() => {
      const b = button(['Import lines from Excel', 'Импорт строк из Excel', 'Excel-ден жолдарды импорттау'])
      if (!b) return false
      b.click()
      return true
    }}>
      <section className="lf-card lf-doc__lines" style={{ height: 520, width: '100%' }}>
        <LFLinesEditor<Demo>
          screenId="lines-import"
          lines={lines}
          onChange={setLines}
          columns={[
            { key: 'a', label: 'Item', grow: true, view: (l) => l.a },
            { key: 'q', label: 'Quantity', num: true, view: (l) => l.q },
          ]}
          blank={() => ({ a: '', q: '' })}
          duplicate={(l) => ({ ...l })}
          isBlank={(l) => l.a === ''}
          max={1000}
          mode={m}
          onModeChange={setM}
          state="ready"
          searchText={(l) => l.a}
          onImport={(ctl) =>
            server
              ? ctl.showResult({ added: 38, refused: [{ row: 12, reason: 'Item NOPE-1 not found' }, { row: 40, reason: 'The quantity must be above zero' }] })
              : ctl.importRows([
              { line: { a: 'GATEA-B-0042 – Wheat bread, sliced', q: '12' } },
              { line: { a: 'GATEA-S-0007 – Sugar, granulated, 1 kg', q: '3' } },
              { line: { a: 'NOPE-1', q: '4' }, reason: 'Item NOPE-1 not found' },
            ])
          }
        />
      </section>
    </Script>,
  )
}

const NOPERM = { ...ACCESS, info: { ...ACCESS.info, permissions: ['StockRead'] } }

function Page({ id, children }: { id?: string; children?: ReactElement }): ReactElement {
  void id
  return children ?? <DocumentPage />
}

const screen = (name: string, initialPath: string, render: () => ReactElement): HarnessScreen => ({ name, routes, initialPath, routePattern: '/:id', render })

export const linesEditorScreens: HarnessScreen[] = [
  { name: 'lines-grid-empty', routes, initialPath: '/?kind=issue', render: () => (mode('grid'), withAuth(<DocumentNewPage />)) },
  screen('lines-grid-1line', '/lines-1', () => (mode('grid'), withAuth(<OpenInEdit><Page /></OpenInEdit>))),
  screen('lines-grid-20lines', '/lines-20', () => (mode('grid'), withAuth(<OpenInEdit><Page /></OpenInEdit>))),
  screen('lines-grid-max', '/lines-1000', () => (mode('grid'), withAuth(<Script step={editThen(() => scrollLines(0))}><Page /></Script>))),
  screen('lines-grid-150', '/lines-150', () => (mode('grid'), withAuth(<Script step={editThen(() => scrollLines(0.4))}><Page /></Script>))),
  screen('lines-grid-1000', '/lines-1000', () => (mode('grid'), withAuth(<Script step={editThen(() => scrollLines(0.7))}><Page /></Script>))),
  // REQ-775 AC4: the save of the 1000-line draft is refused at line 735; the editor brings that far line into view.
  screen('lines-grid-refused', '/lines-1000', () => (mode('grid'), withAuth(
    <Script step={editSaveThen(() => refusedFieldFocused(735))}><Page /></Script>))),
  screen('lines-grid-validation', '/lines-bad', () => (mode('grid'), withAuth(
    <Script step={editThen(() => {
      const save = button(SAVE_LABELS)
      if (!save) return false
      save.click()
      return true
    })}><Page /></Script>))),
  screen('lines-grid-paste', '/lines-1', () => (mode('grid'), withAuth(
    <Script step={editThen(() => pasteInto('GATEA-B-0042\t\t12,5\t340\nGATEA-S-0007\t\t3\t520\nNOPE-1\t\t4\t10'))}><Page /></Script>))),
  screen('lines-grid-scan', '/lines-20', () => (mode('grid'), withAuth(
    <Script step={editThen(holdScan('460004'))}><Page /></Script>))),
  screen('lines-grid-search', '/lines-20', () => (mode('grid'), withAuth(
    <Script step={editThen(() => searchFor('zzz-no-such-line'))}><Page /></Script>))),
  screen('lines-view-draft', '/lines-20', () => (mode('grid'), withAuth(<Page />))),
  screen('lines-grid-readonly', '/lines-posted-150', () => (mode('grid'), withAuth(<Page />))),
  // REQ-775 AC6: the picture set of a 1000-line transfer - the editor and the view, each at the top
  // and at the bottom of the virtual window (the rows in view of a document of 1000 lines).
  screen('lines-transfer-grid-top', '/lines-transfer-1000', () => (mode('grid'), withAuth(
    <Scrolled step={editorWindow(0)} release={holdReady('lines-transfer-grid-top')}><Page /></Scrolled>))),
  screen('lines-transfer-grid-bottom', '/lines-transfer-1000', () => (mode('grid'), withAuth(
    <Scrolled step={editorWindow(1)} release={holdReady('lines-transfer-grid-bottom')}><Page /></Scrolled>))),
  screen('lines-transfer-view-top', '/lines-transfer-1000', () => (mode('grid'), withAuth(
    <Scrolled step={scrollWindow(0)} release={holdReady('lines-transfer-view-top')}><Page /></Scrolled>))),
  screen('lines-transfer-view-bottom', '/lines-transfer-1000', () => (mode('grid'), withAuth(
    <Scrolled step={scrollWindow(1)} release={holdReady('lines-transfer-view-bottom')}><Page /></Scrolled>))),
  screen('lines-form-editing', '/lines-20', () => (mode('form'), withAuth(
    <Script step={editThen(() => {
      const add = button(ADD)
      if (!add) return false
      add.click()
      return true
    })}><Page /></Script>))),
  screen('lines-form-list', '/lines-20', () => (mode('form'), withAuth(<OpenInEdit><Page /></OpenInEdit>))),
  screen('lines-form-readonly', '/lines-posted-150', () => (mode('form'), withAuth(<Page />))),
  screen('lines-form-next', '/lines-1', () => (mode('form'), withAuth(
    <Script step={editThen(() => {
      const next = button(SAVE_NEXT)
      if (next) {
        next.click()
        return true
      }
      const add = button(ADD)
      if (add) add.click()
      return false
    })}><Page /></Script>))),
  {
    name: 'lines-noperm-doc',
    routes,
    initialPath: '/lines-20',
    routePattern: '/:id',
    render: () => (
      <AuthContext.Provider value={AUTH}>
        <AccessStateProvider state={NOPERM}>
          <><DocumentPage /></>
        </AccessStateProvider>
      </AuthContext.Provider>
    ),
  },
  { name: 'lines-grid-import', routes, render: () => <ImportDemo /> },
  { name: 'lines-import-result', routes, render: () => <ImportDemo server /> },
  { name: 'lines-empty-import', routes, render: () => <EmptyImportDemo /> },
  // T-5470: the lines of a stock draft as the window of a phone shows them (the cards of the saved
  // lines), and the same card with the small line form open. The screen mounts the real shell
  // itself (`frame: 'own'`), so the picture shows the top bar and the column of the page the lines
  // stand in - what the phone shows once the user has scrolled down to them.
  { name: 'lines-cards', frame: 'own', routes, render: () => (mode('form'), inShell(<LinesCards />)) },
  { name: 'lines-cards-open', frame: 'own', routes, render: () => (mode('form'), inShell(<LinesCards open />)) },
  { name: 'lines-loading', routes, render: () => <Direct state="loading" /> },
  { name: 'lines-error', routes, render: () => <Direct state="error" /> },
  { name: 'lines-noperm', routes, render: () => <Direct state="noperm" /> },
  { name: 'lines-scan-sample', routes, initialPath: '/?kind=issue', render: () => (mode('grid'), withAuth(
    <Script step={() => {
      const add = button(ADD)
      if (add && !document.querySelector('[data-testid="line-editor-row"]')) {
        add.click()
        return false
      }
      return holdScan('460002')()
    }}><DocumentNewPage /></Script>)) },
]
