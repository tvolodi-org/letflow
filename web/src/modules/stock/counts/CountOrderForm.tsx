/** CountOrderForm — GH 3735 / REQ-702. Create and edit of a draft count order in the detail panel (never a modal).
 *  Sends the whole draft (every key of REQ-700 criterion 2) with the full lists. */
import { useState } from 'react'
import { useIntl } from 'react-intl'
import { Banner } from '@/components/ui/Banner'
import { Button } from '@/components/ui/Button'
import { Checkbox } from '@/components/ui/Checkbox'
import { DetailHeader } from '@/components/ui/DetailHeader'
import { DateTimeField } from '@/components/ui/DateField'
import { Field } from '@/components/ui/Field'
import { FormActions } from '@/components/ui/FormSection'
import { RefPicker } from '@/components/ui/RefPicker'
import { Select } from '@/components/ui/Select'
import { useToast } from '@/hooks/useToast'
import { usePickerOptions, anyPickerTruncated, refOptions } from '../register/stockPickers'
import { TruncatedNotice } from '@/components/ui/TruncatedNotice'
import { MAX_ROWS } from '@/lib/entities/fetchAllRecords'
import { countsApi, type CountOrder } from './counts.api'
import { COUNT_KINDS, EMPTY_ORDER_FORM, buildOrderBody, fieldOf, formFromOrder, orderFormProblems, reasonMessageId, type OrderField, type OrderForm } from './countsModel'
import { useCountsWrite } from './useCountsWrite'

const NONE: never[] = []
const FIELD_LABEL: Record<OrderField, string> = {
  org_unit_id: 'counts.form.orgUnit',
  planned_start: 'counts.form.plannedStart',
  planned_end: 'counts.form.plannedEnd',
  chair_employee_id: 'counts.form.chair',
  location_ids: 'counts.form.locations',
}

export function CountOrderForm({ order, onSaved, onDiscard }: { order?: CountOrder; onSaved: (o: CountOrder) => void; onDiscard: () => void }) {
  const intl = useIntl()
  const t = (id: string) => intl.formatMessage({ id })
  const toast = useToast()
  const [form, setForm] = useState<OrderForm>(order ? formFromOrder(order) : EMPTY_ORDER_FORM)
  const [problems, setProblems] = useState<OrderField[]>([])
  /** What the two date-time fields report: a pair that is half filled is not a moment (GUI audit F23). */
  const [live, setLive] = useState<Partial<Record<OrderField, string>>>({})
  const units = usePickerOptions('org_unit', NONE)
  const people = usePickerOptions('org_employee', NONE)
  const locations = usePickerOptions('location_node', NONE)
  const write = useCountsWrite((body: ReturnType<typeof buildOrderBody>) =>
    order ? countsApi.update(order.id, body) : countsApi.create(body),
  )
  const clear = (key: OrderField) => setProblems((p) => p.filter((x) => x !== key))
  const set = <K extends keyof OrderForm>(key: K) => (value: OrderForm[K]) => {
    setForm((f) => ({ ...f, [key]: value }))
    clear(key as OrderField)
    if (key === 'planned_start') clear('planned_end')
  }
  const toggle = (key: 'member_employee_ids' | 'location_ids', id: string, on: boolean) =>
    {
      setForm((f) => ({ ...f, [key]: on ? [...f[key], id] : f[key].filter((x) => x !== id) }))
      if (key === 'location_ids') clear('location_ids')
    }
  /** What a date-time field reports about itself: the form refuses to send while a pair is half filled. */
  const onProblem = (key: OrderField) => (problem: string | null) =>
    setLive((prev) => {
      if (problem === null) {
        if (!(key in prev)) return prev
        const next = { ...prev }
        delete next[key]
        return next
      }
      if (prev[key] === problem) return prev
      return { ...prev, [key]: problem }
    })

  async function save() {
    // A field that is half filled is not a moment: the form refuses it even when the value of the draft still
    // looks empty (the shared field gives no value for a half-filled pair).
    const found = [...new Set([...orderFormProblems(form), ...(Object.keys(live) as OrderField[])])]
    setProblems(found)
    if (found.length > 0) return
    const res = await write.submit(buildOrderBody(form))
    if (res.ok) {
      toast.success(t(order ? 'counts.toast.saved' : 'counts.toast.created'))
      onSaved(res.data)
    }
  }

  const field = fieldOf(write.error)
  const errorText = write.error ? t(reasonMessageId(write.error)) : undefined
  const localErr = (name: OrderField) => {
    if (!problems.includes(name)) return undefined
    const endOrder = name === 'planned_end' && form.planned_end !== '' && form.planned_start !== ''
    return t(endOrder ? 'counts.form.endBeforeStart' : `counts.form.err.${name}`)
  }
  const err = (name: string) => localErr(name as OrderField) ?? (field === name ? errorText : undefined)
  const memberChoices = people.filter((p) => p.value !== form.chair_employee_id)

  return (
    <>
      {anyPickerTruncated(units, people, locations) && <TruncatedNotice messageId="stock.pickers.truncated" count={MAX_ROWS} />}
      <DetailHeader
        title={t(order ? 'counts.form.titleEdit' : 'counts.form.titleCreate')}
        actions={<Button variant="ghost" size="sm" onClick={onDiscard}>{t('counts.form.discard')}</Button>}
      />
      <div className="lf-card__body lf-form" data-testid="count-order-form">
        {problems.length > 0 && (
          <Banner tone="warning">
            <span>{t('counts.form.required')}</span>{' '}
            <span>{intl.formatMessage({ id: 'counts.form.summary' }, { fields: problems.map((p) => t(FIELD_LABEL[p])).join(', ') })}</span>
          </Banner>
        )}
        {errorText !== undefined && <Banner tone="danger">{errorText}</Banner>}
        {/* REQ-968: the department and the chair of the commission are the shared search-and-choose picker
            (a combobox with the search in the field itself). The department is shown CODE - Name (rule 17:
            the org unit codes are the codes people type), the chair is shown with the name first and the code
            small. The kind of the count keeps the plain list: it holds a fixed word, not a record. */}
        <RefPicker
          name="org_unit_id"
          data-testid="count-field-org-unit"
          label={t('counts.form.orgUnit')}
          value={form.org_unit_id}
          onChange={(v) => set('org_unit_id')(v ?? '')}
          options={refOptions(units)}
          display="codeName"
          error={err('org_unit_id')}
        />
        <Select
          name="kind"
          label={t('counts.form.kind')}
          width="s"
          value={form.kind}
          onChange={set('kind')}
          options={COUNT_KINDS.map((k) => ({ value: k, label: t(`counts.kind.${k}`) }))}
          error={err('kind')}
        />
        {/* The planned times are typed in the shared date-time field: the browser's own input shows mm/dd/yyyy
            on a ru screen (GUI audit F23). The field takes and gives `YYYY-MM-DDTHH:mm`, so the body stays as it was.
            A field that is half filled shows its own reason (it names the field), the form's own message is for a
            field that is empty. */}
        <DateTimeField
          label={t('counts.form.plannedStart')}
          value={form.planned_start}
          error={live.planned_start ? undefined : err('planned_start')}
          showErrors={problems.length > 0}
          onChange={set('planned_start')}
          onProblem={onProblem('planned_start')}
        />
        <DateTimeField
          label={t('counts.form.plannedEnd')}
          value={form.planned_end}
          error={live.planned_end ? undefined : err('planned_end')}
          showErrors={problems.length > 0}
          onChange={set('planned_end')}
          onProblem={onProblem('planned_end')}
        />
        <span className="lf-hint">{t('counts.form.timeHint')}</span>
        <RefPicker
          name="chair_employee_id"
          data-testid="count-field-chair"
          label={t('counts.form.chair')}
          value={form.chair_employee_id}
          onChange={(v) => setForm((f) => ({ ...f, chair_employee_id: v ?? '', member_employee_ids: f.member_employee_ids.filter((m) => m !== v) }))}
          options={refOptions(people)}
          error={err('chair_employee_id')}
        />
        <fieldset className="lf-field" data-testid="members">
          <legend className="lf-label">{t('counts.form.members')}</legend>
          {memberChoices.map((p) => (
            <Checkbox key={p.value} label={p.label} checked={form.member_employee_ids.includes(p.value)} onChange={(on) => toggle('member_employee_ids', p.value, on)} />
          ))}
          {field === 'member_employee_ids' && errorText && <span className="lf-error">{errorText}</span>}
        </fieldset>
        <fieldset className="lf-field" data-testid="locations">
          <legend className="lf-label">{t('counts.form.locations')}</legend>
          {locations.map((l) => (
            <Checkbox key={l.value} label={l.label} checked={form.location_ids.includes(l.value)} onChange={(on) => toggle('location_ids', l.value, on)} />
          ))}
          {err('location_ids') && <span className="lf-error">{err('location_ids')}</span>}
        </fieldset>
        <Checkbox label={t('counts.form.freeze')} checked={form.freeze_locations} onChange={set('freeze_locations')} data-testid="count-freeze" />
        <span className="lf-hint">{t('counts.form.freezeHint')}</span>
        <Field label={t('counts.form.note')} optional error={err('note')}>
          <textarea name="note" rows={3} value={form.note} onChange={(e) => set('note')(e.target.value)} />
        </Field>
        <FormActions
          primary={
            <Button variant="primary" size="md" loading={write.isPending} onClick={() => void save()} data-testid="count-save">
              {t('counts.form.save')}
            </Button>
          }
          saving={write.isPending}
        />
      </div>
    </>
  )
}
