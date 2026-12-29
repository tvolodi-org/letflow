/** REQ-965 harness states: the side group of a two-sided stock document with the shared search-and-choose picker
 *  (the department is the code first, the place and the responsible the name first), the document header with
 *  many places to choose, and the opening lines grid whose place cell searches by itself. The states of the
 *  picker itself live in the fixture of the shared picker (REQ-964). Invented data only. */
import { useState, type ReactElement } from 'react'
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

/** The options of the pickers of the side group: the name and the code apart, as the loader carries them. */
const place = (i: number) => ({ value: `p${i}`, label: `P-${i} – Shelf ${i}`, name: `Shelf ${i}`, code: `P-${i}` })

function Host({ count, fixed, chosen }: { count: number; fixed?: boolean; chosen?: string }): ReactElement {
  const [value, setValue] = useState<SideForm>({ orgUnitId: 'p1', locationId: chosen ?? '', responsibleId: '' })
  const list = Array.from({ length: count }, (_, i) => place(i + 1))
  return (
    <StockIntlProvider>
      <div style={{ maxWidth: 560, padding: 16 }}>
        <SideGroup side="from" value={value} onChange={(p) => setValue({ ...value, ...p })} errors={{}} orgUnits={list} locations={list} employees={list.slice(0, 3)} orgUnitFixed={fixed} />
      </div>
    </StockIntlProvider>
  )
}

const screen = (name: string, props: Parameters<typeof Host>[0]): HarnessScreen => ({ name, routes: [], render: () => <Host {...props} /> })

export const stockPickerScreens: HarnessScreen[] = [
  screen('stock-picker-side', { count: 12 }),
  screen('stock-picker-side-fixed', { count: 12, fixed: true }),
]

const manyOf = (type: string, word: string): EntityRecord[] =>
  Array.from({ length: 12 }, (_, i) => ({
    record_id: `${type}-${i + 1}`,
    entity_type: type,
    field_values: { active: true, name: `${word} ${i + 1}`, code: `${type === 'org_unit' ? 'U' : 'S'}-${i + 1}` },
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

export const stockPickerFormScreens: HarnessScreen[] = [
  { name: 'stock-picker-form-receipt', routes: withManyForm, initialPath: '/?kind=receipt', render: () => withAuth(<DocumentNewPage />) },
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
 *  workspace panel is too narrow and falls back to the one-line form). Line 1 has a place, line 2 has none.
 *  REQ-965: the grid of the opening balance is a wide table (the picker of the place and of the responsible
 *  need room for their control and their header), so the box is as wide as the table needs (T-5333). */
function GridHost(): ReactElement {
  const [lines, setLines] = useState<LineForm[]>([
    { ...emptyLine(), itemId: 'i1', uomId: 'm1', quantity: '12', locationId: 'l3' },
    { ...emptyLine(), itemId: 'i1', uomId: 'm1', quantity: '5' },
  ])
  return (
    <StockIntlProvider>
      <div style={{ maxWidth: 1400, padding: 16 }}>
        <LinesEditor kind="opening" lines={lines} errors={{}} onChange={setLines} />
      </div>
    </StockIntlProvider>
  )
}

export const stockPickerGridScreens: HarnessScreen[] = [
  {
    name: 'stock-picker-grid',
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
