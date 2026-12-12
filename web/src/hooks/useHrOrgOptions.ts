/** useHrOrgOptions — the org units and positions of the tenant, for the HR employee form (HR slice H1,
 *  build row W2; BP-HR-03).
 *
 *  The card belongs to an org employee, so the create form names the unit and the position of that employee.
 *  They are read through the generic entity query (`POST /api/v1/entities/query`), the same read the org
 *  screens use. The reader needs the `EntitiesQuery` permission; a Chief HR Officer who does not hold it
 *  gets no unit to choose, and the screen says so instead of showing empty pickers.
 *
 *  The options carry the NAME and the CODE of the unit or the position, never the raw id: a table shows
 *  readable values (owner checklist 5). */
import { useQuery } from '@tanstack/react-query'
import { useTenantScopedQueryKeys } from '@/api/useTenantScopedQueryKeys'
import { entitiesApi } from '@/api/entities'
import type { EntityRecord } from '@/types/api'

export interface HrOrgOption {
  id: string
  label: string
}

const text = (record: EntityRecord, key: string): string => {
  const value = record.field_values[key]
  return typeof value === 'string' ? value : ''
}

/** The label of a unit or a position: its name, and its code when the name is empty. */
function label(record: EntityRecord): string {
  const name = text(record, 'name')
  const code = text(record, 'code')
  if (name && code) return `${name} (${code})`
  return name || code
}

async function load(type: string): Promise<EntityRecord[]> {
  const page = await entitiesApi.queryRecords(type, { page_size: 200 })
  return page.items ?? []
}

export function useHrOrgOptions() {
  const keys = useTenantScopedQueryKeys()
  const units = useQuery({
    queryKey: keys.hr.orgUnits(),
    queryFn: async () => {
      const records = await load('org_unit')
      return records.map(r => ({ id: r.record_id, label: label(r) }))
    },
    retry: false,
  })
  const positions = useQuery({
    queryKey: keys.hr.orgPositions(),
    queryFn: async () => {
      const records = await load('org_position')
      return records.map(r => ({ id: r.record_id, label: label(r) }))
    },
    retry: false,
  })

  return {
    units: units.data ?? [],
    positions: positions.data ?? [],
    /** True when the units could not be read: the create form then names no unit (the server refuses it). */
    unitsUnavailable: units.isError,
    /** True when the positions could not be read: the create form then names no position. */
    positionsUnavailable: positions.isError,
    loading: units.isLoading || positions.isLoading,
    error: units.isError || positions.isError,
  }
}
