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
  MAX_PERIOD_DAYS,
  MAX_PERIOD_MONTHS,
  MAX_WORK_TYPES,
  errorMessageId,
  validateClassCode,
  validateClassName,
  validateWorkTypes,
  type PeriodUnit,
  type WorkTypeDraft,
} from './maintenanceModel'

/** The key of the create: one per opened form, so a double click cannot make two classes. */
function newKey(): string {
  return globalThis.crypto?.randomUUID?.() ?? `k-${Date.now()}-${Math.random().toString(36).slice(2)}`
}

/** The field a client error of the work types belongs to: the message travels to the field it is about. */
const WORK_ERROR_FIELD: Record<string, 'list' | 'key' | 'name' | 'period' | 'checklist'> = {
  'maintenance.classes.form.errors.workTypesRequired': 'list',
  'maintenance.classes.form.errors.workTypesTooMany': 'list',
  'maintenance.classes.form.errors.workTypeKeyRequired': 'key',
  'maintenance.classes.form.errors.workTypeKeyInvalid': 'key',
  'maintenance.classes.form.errors.workTypeKeyDuplicate': 'key',
  'maintenance.classes.form.errors.workTypeNameRequired': 'name',
  'maintenance.classes.form.errors.workTypePeriodInvalid': 'period',
  'maintenance.classes.form.errors.workTypeChecklistTooLong': 'checklist',
}

/** The number the message of a client error carries: the cap of the rule the error names. */
const WORK_ERROR_MAX: Record<string, number> = {
  'maintenance.classes.form.errors.workTypesTooMany': MAX_WORK_TYPES,
  'maintenance.classes.form.errors.workTypePeriodInvalid': MAX_PERIOD_DAYS,
  'maintenance.classes.form.errors.workTypeChecklistTooLong': MAX_CHECKLIST,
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
  const [workError, setWorkError] = useState<string | null>(null)
  const [serverError, setServerError] = useState<string | null>(null)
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
    onError: (err) => setServerError(t(errorMessageId(err))),
  })

  const submit = () => {
    setServerError(null)
    // The checks of the client are the server's own rules (the server stays the authority): they only
    // save a round trip and show the user what is wrong before the call.
    const codeId = editing ? null : validateClassCode(code)
    const nameId = validateClassName(name)
    const workId = validateWorkTypes(works)
    setCodeError(codeId)
    setNameError(nameId)
    setWorkError(workId)
    if (codeId != null || nameId != null || workId != null) return
    save.mutate()
  }

  const addWork = () => {
    if (works.length >= MAX_WORK_TYPES) return
    setWorks((all) => [...all, { key: '', name: '', period_value: 30, period_unit: 'day', checklist: '' }])
  }
  const removeWork = (index: number) => {
    setWorks((all) => all.filter((_, i) => i !== index))
    setWorkError(null)
  }
  const changeWork = (index: number, patch: Partial<WorkTypeDraft>) => {
    setWorks((all) => all.map((w, i) => (i === index ? { ...w, ...patch } : w)))
  }

  /** The field the client error of the work types belongs to. */
  const workErrorField = workError == null ? null : (WORK_ERROR_FIELD[workError] ?? null)
  /** The message of the client error of the work types; the cap of the rule it names travels with it. */
  const workErrorText =
    workError == null ? null : t(workError, { max: WORK_ERROR_MAX[workError] ?? MAX_WORK_TYPES })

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
        {serverError != null && (
          <p className="lf-error" data-testid="class-form-error">
            {serverError}
          </p>
        )}
        <FormSection>
          <Field
            label={t('maintenance.classes.form.code')}
            hint={t('maintenance.classes.form.codeHint')}
            error={codeError == null ? undefined : t(codeError)}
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
              }}
              data-testid="class-code"
            />
          </Field>
          <Field
            label={t('maintenance.classes.form.name')}
            error={nameError == null ? undefined : t(nameError)}
            data-testid="class-name-field"
          >
            <input
              name="name"
              value={name}
              onChange={(e) => {
                setName(e.target.value)
                if (nameError != null) setNameError(null)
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
          {workErrorText != null && workErrorField === 'list' && (
            <p className="lf-error" data-testid="class-work-error">
              {workErrorText}
            </p>
          )}
          {works.map((wt, index) => (
            <WorkTypeRow
              key={index}
              index={index}
              work={wt}
              errorField={workErrorField}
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
  error: string | null
  onChange: (patch: Partial<WorkTypeDraft>) => void
  onRemove: () => void
}) {
  const intl = useIntl()
  const t = (id: string, values?: Record<string, string | number>) => intl.formatMessage({ id }, values)
  const { work, index, errorField, error } = props
  const maxPeriod = work.period_unit === 'month' ? MAX_PERIOD_MONTHS : MAX_PERIOD_DAYS
  const errorOf = (field: string): string | undefined =>
    error != null && errorField === field ? error : undefined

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
