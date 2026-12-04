/** T-3809 harness states (STOCK-55): the side group, the document header and the opening lines grid with the search
 *  box / searchable place cell. Invented data only. */
import { useEffect, useRef, useState, type ReactElement } from 'react'
import { StockIntlProvider } from '@/modules/stock/StockIntlProvider'
import { SideGroup } from '@/modules/stock/documents/SideGroup'
import type { SideForm } from '@/modules/stock/documents/documentsModel'
import type { HarnessScreen } from '../types'
import { AuthContext, type AuthContextValue } from '@/auth/AuthContext'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import DocumentNewPage from '@/modules/stock/documents/DocumentNewPage'
import { LinesEditor } from '@/modules/stock/documents/LinesEditor'
import { emptyLine, type LineForm } from '@/modules/stock/documents/documentsModel'
import type { EntityRecord, UserSession } from '@/types/api'
import type { FixtureRoute } from '../types'
import { routes as stockRoutes, withAuth } from './stockDocuments'
import { routes as openingRoutes } from './stockOpening'

const place = (i: number) => ({ value: `p${i}`, label: `P-${i} – Shelf ${i}` })

function Host({ count, query, fixed, chosen }: { count: number; query: string; fixed?: boolean; chosen?: string }): ReactElement {
  const [value, setValue] = useState<SideForm>({ orgUnitId: 'p1', locationId: chosen ?? '', responsibleId: '' })
  const box = useRef<HTMLDivElement>(null)
  useEffect(() => {
    if (query === '') return
    const t = window.setTimeout(() => {
      const inputs = box.current?.querySelectorAll<HTMLInputElement>('input[type="search"]') ?? []
      const input = inputs[1]
      if (!input) return
      Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value')?.set?.call(input, query)
      input.dispatchEvent(new Event('input', { bubbles: true }))
    }, 100)
    return () => window.clearTimeout(t)
  }, [query])
  const list = Array.from({ length: count }, (_, i) => place(i + 1))
  return (
    <StockIntlProvider>
      <div ref={box} style={{ maxWidth: 560, padding: 16 }}>
        <SideGroup side="from" value={value} onChange={(p) => setValue({ ...value, ...p })} errors={{}} orgUnits={list} locations={list} employees={list.slice(0, 3)} orgUnitFixed={fixed} />
      </div>
    </StockIntlProvider>
  )
}

const screen = (name: string, props: Parameters<typeof Host>[0]): HarnessScreen => ({ name, routes: [], render: () => <Host {...props} /> })

export const stockSearchSelectScreens: HarnessScreen[] = [
  screen('stock-search-empty', { count: 12, query: '' }),
  screen('stock-search-filtered', { count: 12, query: 'shelf 7' }),
  screen('stock-search-nomatch', { count: 12, query: 'zzz' }),
  screen('stock-search-chosen', { count: 12, query: 'shelf 7', chosen: 'p3' }),
  screen('stock-search-short', { count: 4, query: '' }),
  screen('stock-search-fixed', { count: 12, query: '', fixed: true }),
]

const manyOf = (type: string, word: string): EntityRecord[] =>
  Array.from({ length: 12 }, (_, i) => ({
    record_id: `${type}-${i + 1}`,
    entity_type: type,
    field_values: { active: true, name: `${word} ${i + 1}` },
    deleted: false,
    entity_def_version: '1',
    last_event_global_seq: 1,
  }))

const FORM_BIG: Record<string, EntityRecord[]> = { org_unit: manyOf('org_unit', 'Unit'), location_node: manyOf('location_node', 'Shelf') }

const withManyForm: FixtureRoute[] = stockRoutes.map((r) =>
  r.match('/api/v1/entities/query', 'POST')
    ? {
        ...r,
        reply: (state, path, body) => {
          const type = (body as { entity_type?: string } | undefined)?.entity_type ?? ''
          return FORM_BIG[type] ? { status: 200, body: { items: FORM_BIG[type], next_cursor: null } } : r.reply(state, path, body)
        },
      }
    : r,
)

export const stockSearchFormScreens: HarnessScreen[] = [
  { name: 'stock-search-form-receipt', routes: withManyForm, initialPath: '/?kind=receipt', render: () => withAuth(<DocumentNewPage />) },
]

const gridPlaces: EntityRecord[] = Array.from({ length: 12 }, (_, i) => ({
  record_id: `l${i + 1}`,
  entity_type: 'location_node',
  field_values: { active: true, name: `Shelf ${i + 1}`, code: `P-${i + 1}` },
  deleted: false,
  entity_def_version: '1',
  last_event_global_seq: 1,
}))

const withGridPlaces: FixtureRoute[] = openingRoutes.map((r) =>
  r.match('/api/v1/entities/query', 'POST')
    ? {
        ...r,
        reply: (state, path, body) =>
          (body as { entity_type?: string } | undefined)?.entity_type === 'location_node'
            ? { status: 200, body: { items: gridPlaces, next_cursor: null } }
            : r.reply(state, path, body),
      }
    : r.match('/api/v1/modules/stock/documents/doc-open-draft', 'GET')
      ? {
          ...r,
          reply: (state, path, body) => {
            const res = r.reply(state, path, body) as { status: number; body: { lines: Record<string, unknown>[] } }
            return { ...res, body: { ...res.body, lines: res.body.lines.map((l, i) => (i === 1 ? { ...l, location_id: null } : l)) } }
          },
        }
      : r,
)

const AUTH = { session: { token: 'harness', tenant_id: 'harness-tenant' } as unknown as UserSession, isAuthenticated: true } as unknown as AuthContextValue
const ACCESS = { status: 'ready' as const, info: { roles: [], platform_tenant: false, permissions: ['StockRead', 'StockPost', 'StockReverse'] } }

/** The real stock LinesEditor of an opening document in a wide box (the grid needs the width; a draft in the shared
 *  workspace panel is too narrow and falls back to the one-line form). Line 1 has a place, line 2 has none. */
function GridHost(): ReactElement {
  const [lines, setLines] = useState<LineForm[]>([
    { ...emptyLine(), itemId: 'i1', uomId: 'm1', quantity: '12', locationId: 'l3' },
    { ...emptyLine(), itemId: 'i1', uomId: 'm1', quantity: '5' },
  ])
  return (
    <StockIntlProvider>
      <div style={{ maxWidth: 1100, padding: 16 }}>
        <LinesEditor kind="opening" lines={lines} errors={{}} onChange={setLines} />
      </div>
    </StockIntlProvider>
  )
}

export const stockSearchGridScreens: HarnessScreen[] = [
  {
    name: 'stock-search-grid',
    routes: withGridPlaces,
    render: () => (
      <AuthContext.Provider value={AUTH}>
        <AccessStateProvider state={ACCESS}>
          <GridHost />
        </AccessStateProvider>
      </AuthContext.Provider>
    ),
  },
]
