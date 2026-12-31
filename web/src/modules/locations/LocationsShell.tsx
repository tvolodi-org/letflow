/** LocationsShell — GH 3607 / REQ-671. The shared frame of the locations screens (page header, loading/error through
 *  QueryStateBoundary, toasts), the list query hook and the write-error pieces. */
import { useEffect, useMemo, useState, type ReactNode } from 'react'
import { keepPreviousData, useQuery, type UseQueryResult } from '@tanstack/react-query'
import { useIntl } from 'react-intl'
import { useAuth } from '@/auth/AuthContext'
import { useAccess } from '@/auth/access/useAccess'
import { Banner } from '@/components/ui/Banner'
import { Button } from '@/components/ui/Button'
import { PageHeader } from '@/components/ui/PageHeader'
import { RefPicker, type RefPickerDisplay, type RefPickerOption } from '@/components/ui/RefPicker'
import type { PickerEmptyState } from '@/components/ui/Select'
import { TruncatedNotice } from '@/components/ui/TruncatedNotice'
import { MAX_PAGES, MAX_ROWS, PAGE_SIZE, anyTruncated } from '@/lib/entities/fetchAllRecords'
import { QueryStateBoundary } from '@/components/ui/QueryStateBoundary'
import { useInstalledModules } from '@/hooks/useInstalledModules'
import { classifyError, type RendererState } from '@/utils/classifyError'
import type { EntityQueryFilterClause, EntityRecord } from '@/types/api'
import { fetchAllRecords, locationsApi, type FrozenLocation } from './locations.api'
import { locationsQueryKeys } from './locationsQueryKeys'
import { activeFreezes, errorMessageId, freezeEndMs, reasonOf, textOf } from './locationsModel'
import { STOCK_READ } from './locationsPermissions'

/** All rows of a type matching the filters. `scope` names the filter set in the cache key. */
export function useLocationRows(
  type: string,
  scope: string,
  filters: EntityQueryFilterClause[],
  options: { sortField?: string; enabled?: boolean } = {},
): UseQueryResult<EntityRecord[]> {
  const { session } = useAuth()
  const tenantId = session?.tenant_id ?? ''
  return useQuery({
    queryKey: locationsQueryKeys.list(tenantId, type, scope),
    queryFn: () => fetchAllRecords(type, filters, options.sortField),
    enabled: options.enabled ?? true,
    // a filter change keeps the old rows on screen until the new ones arrive
    placeholderData: keepPreviousData,
    structuralSharing: false, // keeps `truncated` on the list
    retry: false,
  })
}

/** REQ-766: every page of the frozen list. The route pages with an opaque cursor and takes a limit of 200;
 *  the number of pages is bounded, so a server that always answers a cursor cannot spin the screen. */
const NO_FROZEN: FrozenLocation[] = []
/** The biggest delay a browser takes (about 24 days); a longer wait is set again when it is over. */
const MAX_TIMER_MS = 2_147_483_647

async function fetchAllFrozenLocations(): Promise<FrozenLocation[]> {
  const out: FrozenLocation[] = []
  let cursor: string | null = null
  for (let page = 0; page < MAX_PAGES; page++) {
    const answer = await locationsApi.frozenLocations({ limit: PAGE_SIZE, cursor })
    out.push(...answer.rows)
    cursor = answer.next_cursor
    if (!cursor) break
  }
  return out
}

/** REQ-766: the places a stock count has frozen. The route of the stock module is read only when that module is
 *  installed and the reader holds StockRead; otherwise no mark is shown and nothing fails. A freeze whose end
 *  time has passed is not shown, and a freeze that ends while the screen stands goes at that moment. */
export function useFrozenLocations(): FrozenLocation[] {
  const { session } = useAuth()
  const tenantId = session?.tenant_id ?? ''
  const { can } = useAccess()
  const { data: installed } = useInstalledModules({ enabled: can(STOCK_READ) })
  const stockInstalled = (installed ?? []).some((m) => m.module_id === 'stock')
  const query = useQuery({
    queryKey: locationsQueryKeys.frozen(tenantId),
    queryFn: fetchAllFrozenLocations,
    enabled: can(STOCK_READ) && stockInstalled,
    retry: false,
  })
  const rows = query.data ?? NO_FROZEN
  const [now, setNow] = useState(() => Date.now())
  // the mark of a freeze that ends while the screen stands goes at that moment
  useEffect(() => {
    const ends = rows
      .map(freezeEndMs)
      .filter((end) => Number.isFinite(end) && end > Date.now())
      .sort((a, b) => a - b)
    const next = ends[0]
    if (next === undefined) return
    // a timer of more than the biggest delay a browser takes fires at once, so the wait is capped and the
    // effect runs again when it is over
    const delay = Math.min(Math.max(0, next - Date.now()) + 50, MAX_TIMER_MS)
    const timer = window.setTimeout(() => setNow(Date.now()), delay)
    return () => window.clearTimeout(timer)
  }, [rows, now])
  return useMemo(() => activeFreezes(rows, now), [rows, now])
}

export function LocationsShell(props: {
  title: string
  eyebrow?: string
  lede?: string
  queries: UseQueryResult<unknown>[]
  actions?: ReactNode
  children: ReactNode
}) {
  const intl = useIntl()
  const retry = () => props.queries.forEach((q) => void q.refetch())
  const failed = props.queries.find((q) => q.isError)
  const state: RendererState = failed
    ? classifyError(failed.error)
    : props.queries.some((q) => q.isPending && q.fetchStatus !== 'idle')
      ? 'loading'
      : 'success'
  return (
    <>
      <PageHeader title={props.title} eyebrow={props.eyebrow} lede={props.lede} actions={props.actions} />
      {state === 'fetch-failure' ? (
        <Banner
          tone="danger"
          action={
            <Button variant="secondary" size="sm" onClick={retry}>
              {intl.formatMessage({ id: 'locations.common.retry' })}
            </Button>
          }
        >
          {intl.formatMessage({ id: 'locations.common.loadFailed' })}
        </Banner>
      ) : (
        <QueryStateBoundary state={state} onRetry={retry}>
          {anyTruncated(props.queries) && <TruncatedNotice messageId="locations.common.truncated" count={MAX_ROWS} />}
          {props.children}
        </QueryStateBoundary>
      )}
    </>
  )
}

/** The text of a failed write (names the fields of record_payload_invalid, no values). */
export function useErrorText(): (error: unknown, link?: boolean) => string {
  const intl = useIntl()
  return (error, link) =>
    intl.formatMessage(
      { id: errorMessageId(error, { link }) },
      { fields: (reasonOf(error).fields ?? []).join(', ') },
    )
}

/** The message of a failed write, as a danger banner. */
export function LocationsErrorAlert({ error, link }: { error: unknown; link?: boolean }) {
  const errorText = useErrorText()
  if (!error) return null
  return (
    <Banner tone="danger">
      <span id="locations-error">{errorText(error, link)}</span>
    </Banner>
  )
}

/** True when the error marks this input: field_invalid / field_not_allowed naming it, or record_payload_invalid
 *  whose field names include it. */
export function fieldMarked(error: unknown, name: string): boolean {
  const info = reasonOf(error)
  const named = info.field === name || (info.fields ?? []).includes(name)
  return (
    (info.reason === 'field_invalid' || info.reason === 'field_not_allowed' || info.reason === 'record_payload_invalid') &&
    named
  )
}

export function labelOf(rows: EntityRecord[], id: string, dash: string): string {
  const row = rows.find((r) => r.record_id === id)
  return row ? textOf(row, 'name') || textOf(row, 'code') : dash
}

/** The one place where the screens of the module draw a picker of a record (REQ-969): the shared
 *  search-and-choose field of REQ-964. Its test id is `loc-field-<name>`.
 *
 *  The list is the one the screen has already loaded (the screens read it through the query route they
 *  already read), so the picker filters it in the client and asks the server nothing. The empty choice
 *  (the word of the screen) stands first in the list; a field without one holds no value until a row
 *  is chosen. */
export function LocationsPickerField(props: {
  name: string
  label: string
  value: string
  onChange: (v: string) => void
  /** The list the screen has loaded. */
  options?: RefPickerOption[]
  /** The word of the empty choice, for a field that may be empty; it stands first in the list. */
  emptyChoice?: string
  /** `codeName` is `CODE – Title` (the department); the default is the name first and the code small. */
  display?: RefPickerDisplay
  required?: boolean
  error?: string
  hint?: string
  disabled?: boolean
  width?: 's' | 'm' | 'l'
  /** The empty state of a picker whose list holds nothing to choose (REQ-959's prop). */
  emptyState?: PickerEmptyState
}) {
  const options =
    props.options && props.emptyChoice !== undefined
      ? [{ value: '', name: props.emptyChoice }, ...props.options]
      : props.options
  return (
    <RefPicker
      name={props.name}
      data-testid={`loc-field-${props.name}`}
      label={props.label}
      value={props.value === '' && props.emptyChoice === undefined ? null : props.value}
      options={options}
      display={props.display}
      onChange={(v) => props.onChange(v ?? '')}
      error={props.error}
      hint={props.hint}
      disabled={props.disabled}
      width={props.width}
      required={props.required}
      emptyState={props.emptyState}
    />
  )
}
