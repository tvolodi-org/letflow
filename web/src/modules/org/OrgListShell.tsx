/** OrgListShell — GH 3609 / REQ-669. The list query hook and the small form pieces shared by the org screens
 *  (the page frame is OrgScreen). The query hooks here only return results: OrgScreen shows their loading skeleton and
 *  load error itself, in place of a QueryStateBoundary. */
import { keepPreviousData, useQuery, type UseQueryResult } from '@tanstack/react-query'
import { useIntl } from 'react-intl'
import { Link } from 'react-router-dom'
import type { RefObject } from 'react'
import { usersApi } from '@/api/identity'
import { useAuth } from '@/auth/AuthContext'
import { Banner } from '@/components/ui/Banner'
import { Field } from '@/components/ui/Field'
import { ModuleNotInstalledBanner } from '@/components/ui/ModuleNotInstalledBanner'
import { Select, type PickerEmptyState } from '@/components/ui/Select'
import { fieldErrorText, useFormRequired, type FormRequired, type RequiredField } from '@/components/ui/formRequired'
import type { EntityRecord, User } from '@/types/api'
import { ACTIVE_TRUE, DELETED_FALSE, fetchAllRecords } from './org.api'
import { orgQueryKeys } from './orgQueryKeys'
import { useOrgLocale } from './OrgIntlProvider'
import { errorMessageId, reasonOf, textOf } from './orgModel'

/** All rows of a type (deleted rows excluded; retired rows only when asked). */
export function useOrgRows(type: string, includeRetired: boolean, unitId = ''): UseQueryResult<EntityRecord[]> {
  const { session } = useAuth()
  const tenantId = session?.tenant_id ?? ''
  return useQuery({
    queryKey: orgQueryKeys.list(tenantId, type, includeRetired, unitId),
    queryFn: () =>
      fetchAllRecords(type, [
        DELETED_FALSE,
        ...(includeRetired ? [] : [ACTIVE_TRUE]),
        ...(unitId !== '' ? [{ field: 'org_unit_id', op: 'eq' as const, value: unitId }] : []),
      ]),
    // a filter change keeps the old rows on screen (and the filter mounted) until the new ones arrive
    placeholderData: keepPreviousData,
    structuralSharing: false, // keeps `truncated` on the list
    retry: false,
  })
}

/** The message of a failed write, as a danger banner. Names the fields of record_payload_invalid (no values). */
export function OrgErrorAlert({
  error,
  userLinked,
  create,
}: {
  error: unknown
  userLinked?: boolean
  create?: boolean
}) {
  const intl = useIntl()
  if (!error) return null
  const info = reasonOf(error)
  // The server answers 404 both for a module that is not installed and for a record that is gone. A create has no
  // record to be gone, so (unless it names a user) the module route is the cause.
  if (info.status === 404 && create === true && !userLinked) return <ModuleNotInstalledBanner module="org" />
  return (
    <Banner tone="danger">
      {intl.formatMessage({ id: errorMessageId(error, { userLinked }) }, { fields: (info.fields ?? []).join(', ') })}
    </Banner>
  )
}

/** True when the error marks this input (field_invalid / field_not_allowed naming it). */
export function fieldMarked(error: unknown, name: string): boolean {
  const info = reasonOf(error)
  return (
    (info.reason === 'field_invalid' || info.reason === 'field_not_allowed') &&
    (info.field === name || (info.fields ?? []).includes(name))
  )
}

/** A text input in the design system's Field.
 *
 *  `rule` is the rule of the required fields of the form (REQ-961): the field reads its own mark, its
 *  word 'optional' and its error from it. `invalid` marks it with the message of the family, and the
 *  message names the field ("<the label of the field>: <the reason>");
 *  `error` (a ready text) wins over both and is shown next to the field. */
export function OrgTextField(props: {
  name: string
  label: string
  value: string
  onChange: (v: string) => void
  /** The rule of the required fields of the form (REQ-961). */
  rule?: FormRequired
  invalid?: boolean
  error?: string
  hint?: string
  permanent?: boolean
  readOnly?: boolean
  numeric?: boolean
  mono?: boolean
  maxLength?: number
  width?: 's' | 'm' | 'l'
}) {
  const intl = useIntl()
  const locale = useOrgLocale()
  const field = props.rule?.fields.find((f) => f.name === props.name)
  const error =
    props.error ??
    props.rule?.errorFor(props.name) ??
    (props.invalid ? fieldErrorText(props.label, intl.formatMessage({ id: 'org.error.field_invalid' })) : undefined)
  return (
    <Field
      label={props.label}
      error={error}
      hint={props.hint}
      permanent={props.permanent}
      readOnly={props.readOnly}
      mono={props.mono}
      width={props.width}
      locale={locale}
      required={field?.required}
      optional={props.rule !== undefined && field !== undefined ? props.rule.optionalFor(props.name) : undefined}
    >
      <input
        id={`org-field-${props.name}`}
        name={props.name}
        value={props.value}
        inputMode={props.numeric ? 'numeric' : undefined}
        maxLength={props.maxLength}
        onChange={(e) => props.onChange(e.target.value)}
      />
    </Field>
  )
}

export function OrgSelectField(props: {
  name: string
  label: string
  value: string
  onChange: (v: string) => void
  options: { value: string; label: string }[]
  placeholder: string
  /** The rule of the required fields of the form (REQ-961). */
  rule?: FormRequired
  invalid?: boolean
  /** A ready error text: it wins over the error of the rule and over the one of the server. */
  error?: string
  disabled?: boolean
  hint?: string
  permanent?: boolean
  width?: 's' | 'm' | 'l'
  /** The empty state of the picker (REQ-959): what is missing, why it is needed and the
   *  link to the screen that creates it. Drawn under the control when the list is empty. */
  emptyState?: PickerEmptyState
}) {
  const intl = useIntl()
  const locale = useOrgLocale()
  const field = props.rule?.fields.find((f) => f.name === props.name)
  const error =
    props.error ??
    props.rule?.errorFor(props.name) ??
    (props.invalid ? fieldErrorText(props.label, intl.formatMessage({ id: 'org.error.field_invalid' })) : undefined)
  return (
    <Select
      name={props.name}
      label={props.label}
      value={props.value}
      options={props.options}
      placeholder={props.placeholder}
      onChange={props.onChange}
      error={error}
      hint={props.hint}
      permanent={props.permanent}
      disabled={props.disabled}
      width={props.width}
      locale={locale}
      required={field?.required}
      optional={props.rule !== undefined && field !== undefined ? props.rule.optionalFor(props.name) : undefined}
      emptyState={props.emptyState}
    />
  )
}

/** The rule of a required field for an Organization form (REQ-961): the fields the form declares and the
 *  values they hold. The helper of the shared components answers the three questions of the rule (which
 *  fields are wrong, which is the first wrong one, how many fields the form declares). */
export function useOrgRequired(
  fields: readonly RequiredField[],
  values: Record<string, string>,
  formRef: RefObject<HTMLFormElement>,
): FormRequired {
  return useFormRequired(fields, values, formRef, useOrgLocale())
}

/** The empty state of a picker (REQ-959, design rule 25): what is missing, why it is needed and the
 *  link to the screen that creates the missing record. The link is drawn only for a person who may
 *  create it: the caller passes no route when the person may not.
 *
 *  A list that still loads, or that failed to load, is not an empty list (the rule the stock document
 *  form states): no empty state is drawn then, and the field says so in its own hint. The state is
 *  drawn only when the list is loaded, holds no error and offers nothing to choose. */
export function pickerEmptyState<T>(props: {
  /** The list the picker reads: its state decides whether the empty state is drawn at all. */
  list: UseQueryResult<T>
  /** The rows the picker offers: none is what makes the missing record visible. */
  optionCount: number
  /** What is missing: the title of the empty state. */
  text: string
  /** Why the record is needed: the text of the empty state. */
  reason: string
  /** The route of the screen that creates the missing record; without it no link is drawn. */
  to?: string
  /** The label of the link. */
  label?: string
}): PickerEmptyState | undefined {
  if (props.list.isPending || props.list.error !== null || props.optionCount > 0) return undefined
  return {
    text: props.text,
    reason: props.reason,
    link: props.to !== undefined && props.label !== undefined ? <Link to={props.to}>{props.label}</Link> : undefined,
  }
}

/** The hint of a picker whose required reference is missing: why the Save is blocked. While the list of
 *  the picker is not ready (it loads, or it failed to load) the empty state is not drawn, so the field
 *  says that instead; when the list is ready and holds nothing to choose, the empty state next to the
 *  field says it and the hint stays away (one message at a time). */
export function pickerMissingHint<T>(props: {
  /** The list the picker reads. */
  list: UseQueryResult<T>
  /** The rows the picker offers: none means the empty state is drawn next to the field. */
  optionCount: number
  /** The hint while the list still loads. */
  loading: string
  /** The hint while the list failed to load. */
  failed: string
  /** The hint while the list is ready and holds something to choose. */
  missing: string
}): string | undefined {
  if (props.list.error !== null) return props.failed
  if (props.list.isPending) return props.loading
  if (props.optionCount === 0) return undefined
  return props.missing
}

/** The unit filter of the position and employee lists; empty value = all units. */
export function OrgUnitFilter(props: { value: string; onChange: (v: string) => void; options: { value: string; label: string }[] }) {
  const intl = useIntl()
  return (
    <OrgSelectField
      name="unit_filter"
      label={intl.formatMessage({ id: 'org.common.unitFilter' })}
      value={props.value}
      options={props.options}
      placeholder={intl.formatMessage({ id: 'org.common.allUnits' })}
      onChange={props.onChange}
    />
  )
}

/** Users of the tenant for the employee user picker. Kept out of the page's list queries: a 403 (no UsersManage)
 *  must not blank the screen. */
export function useUserSearch(search: string, enabled: boolean): UseQueryResult<User[]> {
  const { session } = useAuth()
  const tenantId = session?.tenant_id ?? ''
  return useQuery({
    queryKey: orgQueryKeys.users(tenantId, search),
    queryFn: async () => (await usersApi.list({ search: search || undefined, page_size: 20 })).items,
    enabled,
    retry: false,
  })
}

export function labelOf(rows: EntityRecord[], id: string, dash: string): string {
  const row = rows.find((r) => r.record_id === id)
  return row ? textOf(row, 'name') || textOf(row, 'code') : dash
}
