/** T-3809 harness states: the real DocumentForm header (receipt) with 12 places and 12 org units, so both drop-downs
 *  carry the search box. Invented data only; reuses the routes of the stock documents fixture. */
import DocumentNewPage from '@/modules/stock/documents/DocumentNewPage'
import type { EntityRecord } from '@/types/api'
import type { FixtureRoute, HarnessScreen } from '../types'
import { routes, withAuth } from './stockDocuments'

const many = (type: string, word: string): EntityRecord[] =>
  Array.from({ length: 12 }, (_, i) => ({
    record_id: `${type}-${i + 1}`,
    entity_type: type,
    field_values: { active: true, name: `${word} ${i + 1}` },
    deleted: false,
    entity_def_version: '1',
    last_event_global_seq: 1,
  }))

const BIG: Record<string, EntityRecord[]> = { org_unit: many('org_unit', 'Unit'), location_node: many('location_node', 'Shelf') }

const withMany: FixtureRoute[] = routes.map((r) =>
  r.match('/api/v1/entities/query', 'POST')
    ? {
        ...r,
        reply: (state, path, body) => {
          const type = (body as { entity_type?: string } | undefined)?.entity_type ?? ''
          return BIG[type] ? { status: 200, body: { items: BIG[type], next_cursor: null } } : r.reply(state, path, body)
        },
      }
    : r,
)

export const stockSearchFormScreens: HarnessScreen[] = [
  { name: 'stock-search-form-receipt', routes: withMany, initialPath: '/?kind=receipt', render: () => withAuth(<DocumentNewPage />) },
]
