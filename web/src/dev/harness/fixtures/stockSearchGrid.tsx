/** T-3809 harness states: the opening document lines grid with 12 places, so the place cell is the searchable cell
 *  (shared Field chrome + chevron). Line 1 has a place chosen, line 2 has none. Invented data only. */
import { useState, type ReactElement } from 'react'
import { AuthContext, type AuthContextValue } from '@/auth/AuthContext'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import { StockIntlProvider } from '@/modules/stock/StockIntlProvider'
import { LinesEditor } from '@/modules/stock/documents/LinesEditor'
import { emptyLine, type LineForm } from '@/modules/stock/documents/documentsModel'
import type { EntityRecord, UserSession } from '@/types/api'
import type { FixtureRoute, HarnessScreen } from '../types'
import { routes as openingRoutes } from './stockOpening'

const places: EntityRecord[] = Array.from({ length: 12 }, (_, i) => ({
  record_id: `l${i + 1}`,
  entity_type: 'location_node',
  field_values: { active: true, name: `Shelf ${i + 1}`, code: `P-${i + 1}` },
  deleted: false,
  entity_def_version: '1',
  last_event_global_seq: 1,
}))

const withPlaces: FixtureRoute[] = openingRoutes.map((r) =>
  r.match('/api/v1/entities/query', 'POST')
    ? {
        ...r,
        reply: (state, path, body) =>
          (body as { entity_type?: string } | undefined)?.entity_type === 'location_node'
            ? { status: 200, body: { items: places, next_cursor: null } }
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
function Host(): ReactElement {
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
    routes: withPlaces,
    render: () => (
      <AuthContext.Provider value={AUTH}>
        <AccessStateProvider state={ACCESS}>
          <Host />
        </AccessStateProvider>
      </AuthContext.Provider>
    ),
  },
]
