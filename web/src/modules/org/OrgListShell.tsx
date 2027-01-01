/** OrgListShell — GH 3609 / REQ-669. The list query hook and the small form pieces shared by the org screens
 *  (the page frame is OrgScreen). The query hooks here only return results: OrgScreen shows their loading skeleton and
 *  load error itself, in place of a QueryStateBoundary. */
import { keepPreviousData, useQuery, useQueryClient, type UseQueryResult } from '@tanstack/react-query'
import { useIntl } from 'react-intl'
import { Link } from 'react-router-dom'
import { useLayoutEffect, useState, type RefObject } from 'react'
import { usersApi } from '@/api/identity'
import { useAuth } from '@/auth/AuthContext'
import { Banner } from '@/components/ui/Banner'
import { Field } from '@/components/ui/Field'
import { ModuleNotInstalledBanner } from '@/components/ui/ModuleNotInstalledBanner'
import { RefPicker, type RefPickerDisplay, type RefPickerLoader, type RefPickerOption } from '@/components/ui/RefPicker'
import type { PickerEmptyState } from '@/components/ui/Select'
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

/** The id of the message of a refused write.
 *
 *  A refusal of one field does not repeat its reason at the top (T-5435): the reason stands under the field
 *  that carries it, and the banner says where to look ("Check the marked fields."). The alert and the two
 *  dialogs of a refused write (the move of a department, the transfer of an employee) read it from here, so
 *  they say the same thing. */
export function orgErrorMessageId(error: unknown, opts: { userLinked?: boolean } = {}): string {
  const info = reasonOf(error)
  if (info.reason === 'field_invalid' || info.reason === 'field_not_allowed') return 'org.error.checkMarkedFields'
  return errorMessageId(error, opts)
}

/** The id of the message of a refused write, for the screens that read it.
 *
 *  The banner of a refused field says where to look ("Check the marked fields.") only when an input of the
 *  form is really marked: the server can refuse a key that no input of the form carries (for example a field
 *  of another module), and then nothing is marked and the banner would point at nothing (T-5435). The marked
 *  input is the one the screen renders with `aria-invalid`, so the state is read after the render. */
export function useOrgErrorText(error: unknown, opts: { userLinked?: boolean } = {}): string {
  const info = reasonOf(error)
  const fieldRefusal = info.reason === 'field_invalid' || info.reason === 'field_not_allowed'
  const [marked, setMarked] = useState(true)
  useLayoutEffect(() => {
    if (!fieldRefusal) return
    setMarked(document.querySelector('[aria-invalid="true"]') !== null)
  }, [error, fieldRefusal])
  if (fieldRefusal && !marked) return 'org.error.unknown'
  return orgErrorMessageId(error, opts)
}

/** The message of a failed write, as a danger banner. Names the fields of record_payload_invalid (no values).
 *
 *  A refusal of one field does not repeat its reason at the top (T-5435): the reason stands under the field
 *  that carries it, and the banner says where to look ("Check the marked fields."). */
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
  const messageId = useOrgErrorText(error, { userLinked })
  if (!error) return null
  const info = reasonOf(error)
  // The server answers 404 both for a module that is not installed and for a record that is gone. A create has no
  // record to be gone, so (unless it names a user) the module route is the cause.
  if (info.status === 404 && create === true && !userLinked) return <ModuleNotInstalledBanner module="org" />
  return (
    <Banner tone="danger">
      {intl.formatMessage({ id: messageId }, { fields: (info.fields ?? []).join(', ') })}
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

/** The one place where the screens of the module draw a picker of a record (REQ-966): the shared
 *  search-and-choose field. Its test id is `org-field-<name>`. */
export function OrgSelectField(props: {
  name: string
  label: string
  value: string
  onChange: (v: string) => void
  /** The list the screen has loaded; a list asked of the server comes through `loadOptions`. */
  options?: RefPickerOption[]
  loadOptions?: RefPickerLoader
  /** The word of the empty choice, for a field that may be empty; it stands first in the list. */
  emptyChoice?: string
  /** `codeName` is `CODE – Title` (the department); the default is the name first and the code small. */
  display?: RefPickerDisplay
  /** The mark of a required field of a form that has no `rule` (a dialog). */
  required?: boolean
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
  const field = props.rule?.fields.find((f) => f.name === props.name)
  const error =
    props.error ??
    props.rule?.errorFor(props.name) ??
    (props.invalid ? fieldErrorText(props.label, intl.formatMessage({ id: 'org.error.field_invalid' })) : undefined)
  // A list that the screen has loaded gets the empty choice here; the loader of a server list
  // carries its own.
  const options =
    props.options && props.emptyChoice !== undefined
      ? [{ value: '', name: props.emptyChoice }, ...props.options]
      : props.options
  return (
    <RefPicker
      name={props.name}
      data-testid={`org-field-${props.name}`}
      label={props.label}
      value={props.value === '' && props.emptyChoice === undefined ? null : props.value}
      options={options}
      loadOptions={props.loadOptions}
      display={props.display}
      onChange={(v) => props.onChange(v ?? '')}
      error={error}
      hint={props.hint}
      permanent={props.permanent}
      disabled={props.disabled}
      width={props.width}
      required={props.required ?? field?.required}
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

/** The unit filter of the position and employee lists; empty value = all units.
 *  It stands in the body of the list card, so it takes the side space of the search above it
 *  (the class `lf-org__filter`, base.css): without it the label and the frame of the filter touched the
 *  edge of the card. */
export function OrgUnitFilter(props: { value: string; onChange: (v: string) => void; options: RefPickerOption[] }) {
  const intl = useIntl()
  return (
    <div className="lf-org__filter">
      <OrgSelectField
        name="unit_filter"
        label={intl.formatMessage({ id: 'org.common.unitFilter' })}
        value={props.value}
        options={props.options}
        emptyChoice={intl.formatMessage({ id: 'org.common.allUnits' })}
        display="codeName"
        onChange={props.onChange}
      />
    </div>
  )
}

/** The first users of the tenant: whether the person may read them, and whether there are any. Kept out of
 *  the page's list queries: a 403 (no UsersManage) must not blank the screen. */
export function useUserSearch(enabled: boolean): UseQueryResult<User[]> {
  const { session } = useAuth()
  const tenantId = session?.tenant_id ?? ''
  return useQuery({
    queryKey: orgQueryKeys.users(tenantId, ''),
    queryFn: async () => (await usersApi.list({ page_size: 20 })).items,
    enabled,
    retry: false,
  })
}

/** The user account as the picker shows it: the display name, and the e-mail as the small second part. */
const userOption = (u: User): RefPickerOption => ({ value: u.id, name: u.display_name || u.email, code: u.email })

/** The loader of the user picker (REQ-966): the server matches the username, the display name or the e-mail,
 *  twenty users at a time. A linked user that the answer does not hold is read by its id, so it is shown
 *  by name and never by its id. */
export function useUserLoader(value: string, emptyChoice: string): RefPickerLoader {
  const { session } = useAuth()
  const tenantId = session?.tenant_id ?? ''
  const queryClient = useQueryClient()
  return async (term) => {
    const search = term.trim()
    const page = await queryClient.fetchQuery({
      queryKey: orgQueryKeys.userPage(tenantId, search),
      queryFn: () => usersApi.list({ search: search || undefined, page_size: 20 }),
      retry: false,
    })
    let current: RefPickerOption | undefined
    if (value !== '' && !page.items.some((u) => u.id === value)) {
      // A linked user that cannot be read stays unnamed; the list itself is still offered.
      current = await queryClient
        .fetchQuery({ queryKey: orgQueryKeys.user(tenantId, value), queryFn: () => usersApi.get(value), retry: false })
        .then(userOption, () => undefined)
    }
    return {
      options: [{ value: '', name: emptyChoice }, ...page.items.map(userOption)],
      current,
      truncated: !!page.next_cursor,
    }
  }
}

export function labelOf(rows: EntityRecord[], id: string, dash: string): string {
  const row = rows.find((r) => r.record_id === id)
  return row ? textOf(row, 'name') || textOf(row, 'code') : dash
}
