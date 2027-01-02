/** stockPickers — GH 3767 / REQ-724. Options of a filter picker: active records of a master type (all pages up to the shared cap).
 *  T-3577 (owner D-233): also the department, location and responsible a user last saved on a stock document, kept in this
 *  browser (one key per tenant and user) and proposed again; without storage nothing is remembered. */
import { useQueries } from '@tanstack/react-query'
import { useAuth } from '@/auth/AuthContext'
import { loadPickerOptions, anyPickerTruncated, type PickerOption } from '@/lib/entities/pickerOptions'
import type { RefPickerDisplay, RefPickerOption } from '@/components/ui/RefPicker'
import type { EntityQueryFilterClause } from '@/types/api'
import { stockQueryKeys } from './stockQueryKeys'
import type { MasterType } from './stockRegisterModel'

export type { PickerOption }
export { anyPickerTruncated }

/** The options of a picker of the shared search-and-choose field (REQ-965): the name and the code of the
 *  record APART, so the picker can draw them in the order of rule 17 (the code first for the kinds people
 *  type and search by). The loader carries both; the families that have not been migrated yet read the
 *  joined label and build an option of their own, so the name of an option they built is empty. */
export const refOptions = (options: readonly PickerOption[]): RefPickerOption[] =>
  options.map((o) => ({ value: o.value, name: o.name ?? '', code: o.code, parents: o.parents }))

/** The text of a record in the display of its kind (rule 17): `CODE – Title` for the kinds people type and
 *  search by (the item, the org unit), `Title – Code` for the rest. The shared picker draws the same text
 *  in its field and in its list; a chip of an active filter stands OUTSIDE the picker, so it builds the
 *  text here (REQ-968). A record with no code shows its name alone; a record with no name (a lot) shows its
 *  code alone. */
export const refOptionText = (o: RefPickerOption, display: RefPickerDisplay): string => {
  const title = o.name ?? ''
  const code = o.code && o.code !== title ? o.code : ''
  if (!title) return code
  if (!code) return title
  return display === 'codeName' ? `${code} – ${title}` : `${title} – ${code}`
}

export function usePickerOptions(type: MasterType, extra: EntityQueryFilterClause[] = [], enabled = true, fresh = false): PickerOption[] {
  return usePickerState(type, extra, enabled, fresh).options
}

/** The options, and for a form that must say why a field is empty: still loading, or the text of a failed read.
 *  `fresh`: read again when the caller mounts, whatever the cache holds. A form takes it: the list beside it may
 *  have read an empty list moments before a record was made (T-5790), and the form would offer nothing. */
export function usePickerState(type: MasterType, extra: EntityQueryFilterClause[] = [], enabled = true, fresh = false): { options: PickerOption[]; loading: boolean; error: string | null } {
  const { session } = useAuth()
  const tenantId = session?.tenant_id ?? ''
  const scope = JSON.stringify(extra)
  // useQueries, not useQuery: a picker is an auxiliary lookup whose failure leaves the options empty; the state of the
  // page itself (loading, error, empty) is drawn by the page's own query and RegisterError.
  const [q] = useQueries({ queries: [{
    queryKey: stockQueryKeys.options(tenantId, type, scope),
    queryFn: () => loadPickerOptions(type, extra),
    // the list carries a `truncated` flag on the array itself; structural sharing would copy it away
    structuralSharing: false,
    enabled,
    retry: false,
    ...(fresh ? { refetchOnMount: 'always' as const } : {}),
  }] })
  // The message of a refusal can be empty (no problem body, no status text): the status then says what happened.
  const failure = q.error as { message?: string; status?: number } | null
  const error = failure ? String(failure.message || failure.status) : null
  return { options: q.data ?? [], loading: q.isPending, error }
}

export type LastChoice = Partial<Record<'orgUnitId' | 'locationId' | 'responsibleId', string>>

const key = (userKey: string) => `letflow.stockDoc.last.${userKey}`

export function loadLast(userKey: string): LastChoice {
  try {
    return (JSON.parse(window.localStorage.getItem(key(userKey)) ?? '{}') as LastChoice | null) ?? {}
  } catch {
    return {}
  }
}

/** An empty value (a field the kind does not have) keeps what was remembered before. */
export function saveLast(userKey: string, choice: LastChoice): void {
  const { orgUnitId, locationId, responsibleId } = choice
  const filled = Object.entries({ orgUnitId, locationId, responsibleId }).filter(([, v]) => v)
  try {
    window.localStorage.setItem(key(userKey), JSON.stringify({ ...loadLast(userKey), ...Object.fromEntries(filled) }))
  } catch {
    // storage unavailable (private mode)
  }
}

/** The id when it is still in the list, else null. */
export const listed = (options: readonly { value: string }[], id: string | undefined): string | null =>
  options.some((o) => o.value === id) ? (id as string) : null
