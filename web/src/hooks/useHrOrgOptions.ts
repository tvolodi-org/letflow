/** useHrOrgOptions — the departments and positions of the tenant, for the HR employee form (HR slice H1,
 *  build row W2; BP-HR-03).
 *
 *  The card belongs to an org employee, so the create form names the unit and the position of that employee.
 *  They are read through the generic entity query (`POST /api/v1/entities/query`), the same read the org
 *  screens use. The reader needs the `EntitiesQuery` permission; a Chief HR Officer who does not hold it
 *  gets no unit to choose, and the screen says so instead of showing empty pickers.
 *
 *  The options carry the NAME and the CODE of the unit or the position, never the raw id: a table shows
 *  readable values (owner checklist 5).
 *
 *  The read PAGES: one page of 200 rows is not the whole list of a company with more units than that, and a
 *  picker that holds a part of the list is a picker that cannot name the rest (owner checklist 15: a limit
 *  is shown to the user, not hidden). The read stops at `MAX_PAGES` pages; when it stops there and the
 *  server still has a next page, the hook says so and the screen names the limit.
 *
 *  The read that FAILED: the screen shows the load error with a retry, so the hook hands the read out
 *  again (`retryUnits/0`, `retryPositions/0`). */
import { useQuery } from '@tanstack/react-query'
import { entitiesApi } from '@/api/entities'
import type { EntityRecord } from '@/types/api'
import { parentsOf } from '@/lib/entities/pickerOptions'

export interface HrOrgOption {
  id: string
  label: string
  /** The unit or the position is retired (`active` false): the pickers of the create form do not offer it (the
   *  server refuses it), but the card of an employee still names the retired unit it belongs to. */
  active: boolean
  /** The unit of a position (`org_unit_id`): the picker offers the positions of the chosen unit only. */
  unitId?: string
  /** The code of the unit or the position, apart from its name (the pickers draw the two apart). */
  code?: string
  /** The names of the parent units, root first: the second line of a row of the unit picker. */
  parents?: string
  /** The name of a position per language, when the record holds one (T-5366: the position of a signer). */
  nameRu?: string
  nameKk?: string
  name?: string
}

/** The page of the read: the maximum the server accepts (`Letflow.Api.Pagination.max_page_size/0`). */
const PAGE_SIZE = 200

/** The bound of the read: ten pages of 200 rows are 2000 units, far above the size of a real company. */
const MAX_PAGES = 10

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

/** One option of a picker: the unit or the position, its name and its code, and whether it is retired. */
function option(record: EntityRecord): HrOrgOption {
  return {
    id: record.record_id,
    label: label(record),
    // A record that does not carry the flag is an active one: only an explicit `false` is a retired record.
    active: record.field_values['active'] !== false,
    unitId: text(record, 'org_unit_id') || undefined,
    name: text(record, 'name') || undefined,
    code: text(record, 'code') || undefined,
    nameRu: text(record, 'name_ru') || undefined,
    nameKk: text(record, 'name_kk') || undefined,
  }
}

/** One read of a list: the rows and whether the read stopped at the bound with rows behind it. */
interface HrOrgRead {
  records: EntityRecord[]
  truncated: boolean
}

/** Reads a list page by page until the server has no next page, or the bound is reached. */
async function load(type: string): Promise<HrOrgRead> {
  const records: EntityRecord[] = []
  let cursor: string | undefined
  for (let page = 0; page < MAX_PAGES; page++) {
    const result = await entitiesApi.queryRecords(type, {
      page_size: PAGE_SIZE,
      ...(cursor ? { cursor } : {}),
    })
    records.push(...(result.items ?? []))
    const next = result.next_cursor
    if (!next) return { records, truncated: false }
    cursor = next
  }
  // The bound is reached and the server still has a next page: the list is longer than the read.
  return { records, truncated: true }
}

/** `keys` are the HR module's query keys (`useHrQueryKeys()`): the screen passes them in. */
export function useHrOrgOptions(keys: {
  orgUnits: () => readonly unknown[]
  orgPositions: () => readonly unknown[]
}) {
  const units = useQuery({
    queryKey: keys.orgUnits(),
    queryFn: async () => {
      const read = await load('org_unit')
      const parents = parentsOf('org_unit', read.records)
      return {
        options: read.records.map((r) => ({ ...option(r), parents: parents(r.record_id) })),
        truncated: read.truncated,
      }
    },
    retry: false,
  })
  const positions = useQuery({
    queryKey: keys.orgPositions(),
    queryFn: async () => {
      const read = await load('org_position')
      return { options: read.records.map(option), truncated: read.truncated }
    },
    retry: false,
  })

  return {
    units: units.data?.options ?? [],
    positions: positions.data?.options ?? [],
    /** True when the units could not be read: the create form then names no unit (the server refuses it). */
    unitsUnavailable: units.isError,
    /** True when the positions could not be read: the create form then names no position. */
    positionsUnavailable: positions.isError,
    /** True when the read of the units stopped at the bound: the screen says that the list is a part. */
    unitsTruncated: units.data?.truncated ?? false,
    /** True when the read of the positions stopped at the bound: the screen says that the list is a part. */
    positionsTruncated: positions.data?.truncated ?? false,
    loading: units.isLoading || positions.isLoading,
    error: units.isError || positions.isError,
    /** The read of the units again: the retry of the load error (the screen offers it). */
    retryUnits: () => units.refetch(),
    /** The read of the positions again: the retry of the load error (the screen offers it). */
    retryPositions: () => positions.refetch(),
  }
}
