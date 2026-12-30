/** LocationsShell — GH 3607 / REQ-671. The shared frame of the locations screens (page header, loading/error through
 *  QueryStateBoundary, toasts), the list query hook and the write-error pieces. */
import type { ReactNode } from 'react'
import { keepPreviousData, useQuery, type UseQueryResult } from '@tanstack/react-query'
import { useIntl } from 'react-intl'
import { useAuth } from '@/auth/AuthContext'
import { Banner } from '@/components/ui/Banner'
import { Button } from '@/components/ui/Button'
import { PageHeader } from '@/components/ui/PageHeader'
import { RefPicker, type RefPickerDisplay, type RefPickerOption } from '@/components/ui/RefPicker'
import type { PickerEmptyState } from '@/components/ui/Select'
import { TruncatedNotice } from '@/components/ui/TruncatedNotice'
import { MAX_ROWS, anyTruncated } from '@/lib/entities/fetchAllRecords'
import { QueryStateBoundary } from '@/components/ui/QueryStateBoundary'
import { classifyError, type RendererState } from '@/utils/classifyError'
import type { EntityQueryFilterClause, EntityRecord } from '@/types/api'
import { fetchAllRecords } from './locations.api'
import { locationsQueryKeys } from './locationsQueryKeys'
import { errorMessageId, reasonOf, textOf } from './locationsModel'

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
