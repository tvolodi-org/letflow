/** assetsPickers — T-1334 / C14. Options of a filter picker: active records of a master type (all pages up to the shared cap). */
import { useQueries } from '@tanstack/react-query'
import { useAuth } from '@/auth/AuthContext'
import { entitiesApi } from '@/api/entities'
import type { RefPickerDisplay, RefPickerOption } from '@/components/ui/RefPicker'
import { loadPickerOptions, anyPickerTruncated, type PickerOption } from '@/lib/entities/pickerOptions'
import { labelOfRecord, partsOfRecord } from '@/lib/references/referenceLabel'
import type { EntityQueryFilterClause } from '@/types/api'
import { assetsQueryKeys } from './assetsQueryKeys'
import type { MasterType } from './register/registerModel'

export type { PickerOption }
export { anyPickerTruncated }

/** One shared empty list: a new [] on every render while loading would change every memo keyed on the options. */
const NO_OPTIONS: PickerOption[] = []

export type PickerStatus = 'loading' | 'error' | 'ready'

export function usePickerOptions(type: MasterType, extra: EntityQueryFilterClause[] = [], enabled = true): PickerOption[] {
  return usePickerState(type, extra, enabled).options
}

/** The options and whether they are loading, failed or ready (a first-use notice must not flash while loading). */
export function usePickerState(type: MasterType, extra: EntityQueryFilterClause[] = [], enabled = true): { options: PickerOption[]; status: PickerStatus } {
  const { session } = useAuth()
  const tenantId = session?.tenant_id ?? ''
  const scope = JSON.stringify(extra)
  // useQueries, not useQuery: a picker is an auxiliary lookup whose failure leaves the options empty; the state of the
  // page itself (loading, error, empty) is drawn by the page's own query and RegisterError.
  const [q] = useQueries({ queries: [{
    queryKey: assetsQueryKeys.options(tenantId, type, scope),
    queryFn: () => loadPickerOptions(type, extra),
    // the list carries a `truncated` flag on the array itself; structural sharing would copy it away
    structuralSharing: false,
    enabled,
    retry: false,
  }] })
  const status: PickerStatus = q.isError ? 'error' : q.isSuccess ? 'ready' : 'loading'
  return { options: q.data ?? NO_OPTIONS, status }
}

/** The options of the shared search-and-choose picker (REQ-970): the name and the code of the record apart. */
export const refOptions = (options: readonly PickerOption[]): RefPickerOption[] =>
  options.map((o) => ({ value: o.value, name: o.name ?? '', code: o.code, parents: o.parents }))

/** The text the picker shows for a chosen record, for a filter chip that names it the same way. */
export function refText(option: PickerOption, display: RefPickerDisplay): string {
  const name = option.name ?? ''
  const code = option.code && option.code !== name ? option.code : ''
  return (display === 'codeName' ? [code, name] : [name, code]).filter((p) => p !== '').join(' – ') || option.label
}

/** The options, and the record the field holds when the list does not hold it (retired, or past the cap): a
 *  stored value stays visible by its name. It is read by its id, only once the list is there without it. */
export function useWithCurrent(type: MasterType, state: { options: PickerOption[]; status: PickerStatus }, id: string): PickerOption[] {
  const { session } = useAuth()
  const tenantId = session?.tenant_id ?? ''
  const missing = state.status === 'ready' && id !== '' && !state.options.some((o) => o.value === id)
  const [q] = useQueries({ queries: [{
    queryKey: assetsQueryKeys.options(tenantId, type, `current:${id}`),
    queryFn: () => entitiesApi.queryRecords(type, { filters: [{ field: 'record_id', op: 'in' as const, value: [id] }], page_size: 1 }),
    enabled: missing,
    retry: false,
  }] })
  const record = missing ? q.data?.items.find((r) => r.record_id === id) : undefined
  if (!record) return state.options
  const { name, code } = partsOfRecord(type, record)
  return [...state.options, { value: id, label: labelOfRecord(type, record) ?? '', name, code: code || undefined }]
}
