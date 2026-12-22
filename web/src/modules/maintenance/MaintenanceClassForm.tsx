/** MaintenanceClassForm — BP-MAINTENANCE-24 (M-6, REQ-914): the form of an equipment class: the code and the
 *  name of the class, the work types it repeats and, on an edit, the state of the class. The form is the
 *  detail pane of the list of the classes (the rule 2a of the design system: one record is written in the
 *  pane of its list, never on a page of its own), so the address `admin/maintenance/classes/new` opens it
 *  in that pane and the list stays on the screen while it is open.
 *
 *  The server stays the authority: the checks of the client only save a round trip, and a refusal of the
 *  server is shown in words through `errorMessageId`, never as a code. A create sends one idempotency key
 *  per opened form, so a second click cannot make a second class. */
import { useState } from 'react'
import { useMutation } from '@tanstack/react-query'
import { useIntl } from 'react-intl'
import { Button } from '@/components/ui/Button'
import { Switch } from '@/components/ui/Checkbox'
import { DetailHeader } from '@/components/ui/DetailHeader'
import { Field } from '@/components/ui/Field'
import { FormActions, FormRow, FormSection } from '@/components/ui/FormSection'
import { Select } from '@/components/ui/Select'
import { maintenanceApi, type MaintenanceClass, type WorkType } from './maintenance.api'
import {
  MAX_CHECKLIST,
  MAX_CLASS_NAME,
  MAX_PERIOD_DAYS,
  MAX_PERIOD_MONTHS,
  MAX_WORK_TYPES,
  checkWorkTypes,
  errorMessageId,
  reasonOf,
  validateClassCode,
  validateClassName,
  type PeriodUnit,
  type WorkTypeDraft,
  type WorkTypesError,
} from './maintenanceModel'

/** The key of the create: one per opened form, so a double click cannot make two classes. */
function newKey(): string {
  return globalThis.crypto?.randomUUID?.() ?? `k-${Date.now()}-${Math.random().toString(36).slice(2)}`
}

/** The field a refusal of the server belongs to, when it names one: the message travels to the field it is
 *  about (the rule 3 of the design system: a write error is shown in the form, next to its field). A refusal
 *  that names no field (the code of the answer, a 403) stays a paragraph above the form. */
const SERVER_ERROR_FIELD: Record<string, 'code' | 'name' | 'works' | null> = {
  class_code_taken: 'code',
  code_invalid: 'code',
  name_required: 'name',
  work_types_invalid: 'works',
  work_type_invalid: 'works',
  work_type_key_duplicate: 'works',
}

/** The field a client error of the work types belongs to: the message travels to the field it is about. */
const WORK_ERROR_FIELD: Record<string, 'list' | 'key' | 'name' | 'period' | 'checklist'> = {
  'maintenance.classes.form.errors.workTypesRequired': 'list',
  'maintenance.classes.form.errors.workTypesTooMany': 'list',
  'maintenance.classes.form.errors.workTypeKeyRequired': 'key',
  'maintenance.classes.form.errors.workTypeKeyInvalid': 'key',
  'maintenance.classes.form.errors.workTypeKeyDuplicate': 'key',
  'maintenance.classes.form.errors.workTypeNameRequired': 'name',
  'maintenance.classes.form.errors.workTypeNameTooLong': 'name',
  'maintenance.classes.form.errors.workTypePeriodInvalid': 'period',
  'maintenance.classes.form.errors.workTypeChecklistTooLong': 'checklist',
}

/** The number the message of a client error carries: the cap of the rule the error names. */
const WORK_ERROR_MAX: Record<string, number> = {
  'maintenance.classes.form.errors.workTypesTooMany': MAX_WORK_TYPES,
  'maintenance.classes.form.errors.workTypePeriodInvalid': MAX_PERIOD_DAYS,
  'maintenance.classes.form.errors.workTypeChecklistTooLong': MAX_CHECKLIST,
  'maintenance.classes.form.errors.workTypeNameTooLong': MAX_CLASS_NAME,
}

/** The work types of a class as the editor holds them: the same keys the server stores. */
function draftsOf(workTypes: WorkType[]): WorkTypeDraft[] {
  return workTypes.map((w) => ({
    key: w.key,
    name: w.name,
    period_value: w.period_value,
    period_unit: w.period_unit,
    checklist: w.checklist,
  }))
}

/** The body of the work types: exactly the keys the server accepts. */
function bodyOf(works: WorkTypeDraft[]): WorkType[] {
  return works.map((w) => ({
    key: w.key,
    name: w.name,
    period_value: w.period_value,
    period_unit: w.period_unit,
    checklist: w.checklist,
  }))
}

export interface MaintenanceClassFormProps {
  /** `create` writes a new class, `edit` changes the one the pane holds. */
  mode: 'create' | 'edit'
  /** The class of the edit; the create form has none. */
  klass?: MaintenanceClass
  /** The pane closes: the form is the pane of the list, so Cancel closes the pane and not a page. */
  onCancel: () => void
  /** The class is saved: the pane reads the record again and the list tells the user. */
  onSaved: (id: string) => void
}

export default function MaintenanceClassForm(props: MaintenanceClassFormProps): React.ReactElement {
  const intl = useIntl()
  const t = (id: string, values?: Record<string, string | number>) => intl.formatMessage({ id }, values)
  const editing = props.mode === 'edit'
  const klass = props.klass

  const [code, setCode] = useState(klass?.code ?? '')
  const [name, setName] = useState(klass?.name ?? '')
  const [active, setActive] = useState(klass?.active ?? true)
  const [works, setWorks] = useState<WorkTypeDraft[]>(draftsOf(klass?.work_types ?? []))
  // The errors of the client are message ids: the form shows the message and puts it on the field it
  // belongs to.
  const [codeError, setCodeError] = useState<string | null>(null)
  const [nameError, setNameError] = useState<string | null>(null)
  const [workError, setWorkError] = useState<WorkTypesError | null>(null)
  // The refusal of the server: the message id and the field it names (null when it names none).
  const [serverError, setServerError] = useState<{ id: string; field: 'code' | 'name' | 'works' | null } | null>(
    null,
  )
  // One key per opened form: the create sends it, the change of a class does not (the route takes no key).
  const [key] = useState(newKey)

  const save = useMutation({
    mutationFn: async () => {
      if (editing) {
        return maintenanceApi.updateClass(klass?.id as string, {
          name,
          work_types: bodyOf(works),
          active,
        })
      }
      return maintenanceApi.createClass({ code, name, work_types: bodyOf(works) }, key)
    },
    onSuccess: (saved) => props.onSaved(saved.id),
    onError: (err) => {
      // The refusal travels to the field it names; a refusal that names no field stays above the form.
      const reason = reasonOf(err).reason
      const field = reason == null ? null : (SERVER_ERROR_FIELD[reason] ?? null)
      setServerError({ id: errorMessageId(err), field })
    },
  })

  const submit = () => {
    setServerError(null)
    // The checks of the client are the server's own rules (the server stays the authority): they only
    // save a round trip and show the user what is wrong before the call.
    const codeId = editing ? null : validateClassCode(code)
    const nameId = validateClassName(name)
    const workFound = checkWorkTypes(works)
    setCodeError(codeId)
    setNameError(nameId)
    setWorkError(workFound)
    if (codeId != null || nameId != null || workFound != null) return
    save.mutate()
  }

  const addWork = () => {
    if (works.length >= MAX_WORK_TYPES) return
    setWorks((all) => [...all, { key: '', name: '', period_value: 30, period_unit: 'day', checklist: '' }])
  }
  const removeWork = (index: number) => {
    setWorks((all) => all.filter((_, i) => i !== index))
    setWorkError(null)
    if (serverError?.field === 'works') setServerError(null)
  }
  const changeWork = (index: number, patch: Partial<WorkTypeDraft>) => {
    setWorks((all) => all.map((w, i) => (i === index ? { ...w, ...patch } : w)))
    // The error of the work types is stale once the user changes a row: the other fields of the form
    // clear their error on a change, and this one does the same.
    if (workError != null) setWorkError(null)
    if (serverError?.field === 'works') setServerError(null)
  }

  /** The field the client error of the work types belongs to. */
  const workErrorField = workError == null ? null : (WORK_ERROR_FIELD[workError.id] ?? null)
  /** The row the client error of the work types belongs to; null when it belongs to the list itself. */
  const workErrorRow = workError?.row ?? null
  /** The message of the client error of the work types; the cap of the rule it names travels with it. */
  const workErrorText =
    workError == null ? null : t(workError.id, { max: WORK_ERROR_MAX[workError.id] ?? MAX_WORK_TYPES })
  /** The message the list of the work types shows above itself: the rule of the list itself, or the refusal
   *  of the server that names the work types. */
  const workListText =
    workErrorField === 'list'
      ? workErrorText
      : serverError?.field === 'works'
        ? t(serverError.id)
        : null
  /** The message of the code field: the check of the client, or the refusal of the server that names it. */
  const codeMessage = codeError ?? (serverError?.field === 'code' ? serverError.id : null)
  /** The message of the name field: the check of the client, or the refusal of the server that names it. */
  const nameMessage = nameError ?? (serverError?.field === 'name' ? serverError.id : null)

  const dirty = editing
    ? name !== (klass?.name ?? '') ||
      active !== (klass?.active ?? true) ||
      JSON.stringify(bodyOf(works)) !== JSON.stringify(bodyOf(draftsOf(klass?.work_types ?? [])))
    : code !== '' || name !== '' || works.length > 0

  return (
    <>
      <DetailHeader
        title={t(editing ? 'maintenance.classes.form.edit' : 'maintenance.classes.form.new')}
        path={editing ? (klass?.code ?? '') : undefined}
      />
      <form
        className="lf-form"
        aria-label={t(editing ? 'maintenance.classes.form.edit' : 'maintenance.classes.form.new')}
        onSubmit={(e) => {
          e.preventDefault()
          submit()
        }}
      >
        {serverError != null && serverError.field == null && (
          <p className="lf-error" data-testid="class-form-error">
            {t(serverError.id)}
          </p>
        )}
        <FormSection>
          <Field
            label={t('maintenance.classes.form.code')}
            hint={t('maintenance.classes.form.codeHint')}
            error={codeMessage == null ? undefined : t(codeMessage)}
            readOnly={editing}
            data-testid="class-code-field"
          >
            <input
              name="code"
              value={code}
              readOnly={editing}
              onChange={(e) => {
                setCode(e.target.value)
                if (codeError != null) setCodeError(null)
                if (serverError?.field === 'code') setServerError(null)
              }}
              data-testid="class-code"
            />
          </Field>
          <Field
            label={t('maintenance.classes.form.name')}
            error={nameMessage == null ? undefined : t(nameMessage, { max: MAX_CLASS_NAME })}
            data-testid="class-name-field"
          >
            <input
              name="name"
              value={name}
              onChange={(e) => {
                setName(e.target.value)
                if (nameError != null) setNameError(null)
                if (serverError?.field === 'name') setServerError(null)
              }}
              data-testid="class-name"
            />
          </Field>
          {editing && (
            <Switch
              label={t('maintenance.classes.form.active')}
              checked={active}
              onChange={setActive}
              data-testid="class-active"
            />
          )}
        </FormSection>
        <FormSection title={t('maintenance.classes.form.workTypes')}>
          {workListText != null && (
            <p className="lf-error" data-testid="class-work-error">
              {workListText}
            </p>
          )}
          {works.map((wt, index) => (
            <WorkTypeRow
              key={index}
              index={index}
              work={wt}
              errorField={workErrorField}
              errorRow={workErrorRow}
              error={workErrorText}
              onChange={(patch) => changeWork(index, patch)}
              onRemove={() => removeWork(index)}
            />
          ))}
          <div className="lf-btn-row">
            <Button
              variant="secondary"
              size="sm"
              onClick={addWork}
              disabled={works.length >= MAX_WORK_TYPES}
              title={
                works.length >= MAX_WORK_TYPES
                  ? t('maintenance.classes.form.workTypesCap', { max: MAX_WORK_TYPES })
                  : undefined
              }
              data-testid="class-work-add"
            >
              {t('maintenance.classes.form.addWork')}
            </Button>
          </div>
          {works.length >= MAX_WORK_TYPES && (
            <p className="lf-hint" data-testid="class-work-cap">
              {t('maintenance.classes.form.workTypesCap', { max: MAX_WORK_TYPES })}
            </p>
          )}
        </FormSection>
        <FormActions
          dirty={dirty}
          saving={save.isPending}
          primary={
            <Button
              variant="primary"
              size="md"
              type="submit"
              disabled={save.isPending}
              data-testid="class-save"
            >
              {t('maintenance.classes.form.save')}
            </Button>
          }
          secondary={
            <Button variant="ghost" size="md" onClick={props.onCancel} data-testid="class-cancel">
              {t('maintenance.classes.form.cancel')}
            </Button>
          }
        />
      </form>
    </>
  )
}

/** One work type of the editor: its key, its name, the period it repeats in and its checklist. */
function WorkTypeRow(props: {
  index: number
  work: WorkTypeDraft
  /** The field the client error of the list belongs to, if any. */
  errorField: string | null
  /** The row the client error belongs to; null when it belongs to the list itself. */
  errorRow: number | null
  error: string | null
  onChange: (patch: Partial<WorkTypeDraft>) => void
  onRemove: () => void
}) {
  const intl = useIntl()
  const t = (id: string, values?: Record<string, string | number>) => intl.formatMessage({ id }, values)
  const { work, index, errorField, errorRow, error } = props
  const maxPeriod = work.period_unit === 'month' ? MAX_PERIOD_MONTHS : MAX_PERIOD_DAYS
  // The error belongs to the row that holds the wrong value: the other rows stay clean.
  const errorOf = (field: string): string | undefined =>
    error != null && errorField === field && errorRow === index ? error : undefined

  return (
    <FormSection title={t('maintenance.classes.form.workType', { n: index + 1 })}>
      <FormRow>
        <Field
          label={t('maintenance.classes.form.workKey')}
          width="s"
          error={errorOf('key')}
          data-testid={`class-work-key-field-${index}`}
        >
          <input
            name={`work_key_${index}`}
            value={work.key}
            onChange={(e) => props.onChange({ key: e.target.value })}
            data-testid={`class-work-key-${index}`}
          />
        </Field>
        <Field
          label={t('maintenance.classes.form.workName')}
          width="m"
          error={errorOf('name')}
          data-testid={`class-work-name-field-${index}`}
        >
          <input
            name={`work_name_${index}`}
            value={work.name}
            onChange={(e) => props.onChange({ name: e.target.value })}
            data-testid={`class-work-name-${index}`}
          />
        </Field>
      </FormRow>
      <FormRow>
        <Field
          label={t('maintenance.classes.form.periodValue')}
          width="s"
          error={errorOf('period')}
          data-testid={`class-work-period-field-${index}`}
        >
          <input
            type="number"
            name={`work_period_${index}`}
            min={1}
            max={maxPeriod}
            value={Number.isFinite(work.period_value) ? String(work.period_value) : ''}
            onChange={(e) => props.onChange({ period_value: Number(e.target.value) })}
            data-testid={`class-work-period-${index}`}
          />
        </Field>
        <Select
          name={`work_unit_${index}`}
          label={t('maintenance.classes.form.periodUnit')}
          width="s"
          value={work.period_unit}
          options={[
            { value: 'day', label: t('maintenance.classes.form.unit.day') },
            { value: 'month', label: t('maintenance.classes.form.unit.month') },
          ]}
          onChange={(v) => props.onChange({ period_unit: v as PeriodUnit })}
        />
      </FormRow>
      <Field
        label={t('maintenance.classes.form.checklist')}
        error={errorOf('checklist')}
        data-testid={`class-work-checklist-field-${index}`}
      >
        <textarea
          name={`work_checklist_${index}`}
          rows={2}
          value={work.checklist}
          onChange={(e) => props.onChange({ checklist: e.target.value })}
          data-testid={`class-work-checklist-${index}`}
        />
      </Field>
      <div className="lf-btn-row">
        <Button
          variant="ghost"
          size="sm"
          onClick={props.onRemove}
          data-testid={`class-work-remove-${index}`}
        >
          {t('maintenance.classes.form.removeWork')}
        </Button>
      </div>
    </FormSection>
  )
}
