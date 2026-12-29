/** SideGroup — GH 3853 / REQ-723. One side (From or To) of a transfer, hand over or return: department, location and
 *  responsible in a labelled group. A refusal that names the whole side (not_linked, employee_not_active) shows under
 *  the legend. The option lists come from the form, which loads each picker once for both groups. */
import { useIntl } from 'react-intl'
import { type PickerEmptyState } from '@/components/ui/Select'
import { RefPicker } from '@/components/ui/RefPicker'
import { FieldMic } from '../voice/FieldMic'
import { refOptions, type PickerOption } from '../register/stockPickers'
import type { SideForm } from './documentsModel'

/** REQ-959: the empty state of each picker of the group (what is missing, why it is needed, the link to the
 *  screen that creates it). A picker that carries no state draws exactly as before. */
export interface PickerEmptyStates {
  orgUnit?: PickerEmptyState
  location?: PickerEmptyState
  responsible?: PickerEmptyState
}

export interface SideGroupProps {
  side: 'from' | 'to'
  value: SideForm
  onChange: (patch: Partial<SideForm>) => void
  /** Message ids by key: `side.<side>` (whole group) and `side.<side>.<field>`. */
  errors: Record<string, string>
  orgUnits: PickerOption[]
  locations: PickerOption[]
  employees: PickerOption[]
  /** Edit mode: this side's department is the document's department and cannot change. */
  orgUnitFixed?: boolean
  /** T-3577: why a field is empty (or why its list could not be read). */
  hints?: Partial<Record<keyof SideForm, string>>
  /** REQ-959: the empty state of each picker of the group. */
  emptyStates?: PickerEmptyStates
}

export function SideGroup({ side, value, onChange, errors, orgUnits, locations, employees, orgUnitFixed, hints = {}, emptyStates = {} }: SideGroupProps) {
  const intl = useIntl()
  const t = (id: string) => intl.formatMessage({ id })
  const err = (field: string) => (errors[`side.${side}.${field}`] ? t(errors[`side.${side}.${field}`]) : undefined)
  const group = errors[`side.${side}`]
  const label = t(`stock.doc.side.${side}`)
  return (
    <fieldset data-testid={`side-${side}`} aria-label={label} className="lf-doc__group lf-doc__group--side">
      <legend>{label}</legend>
      {group && <p role="alert">{t(group)}</p>}
      <div className="lf-doc__fields">
      {/* REQ-965 (T-5333): the microphone stands INSIDE the box of the field, so the field has no room for the
          long word of the shared picker ("Search by name or code"): the kk variant was cut under it. These
          fields take the short word of the family ("Choose"), the word the plain list of the family showed. */}
      {!orgUnitFixed ? (
      <FieldMic target="org_unit" field={t('stock.col.orgUnit')} options={orgUnits} onPick={(id) => onChange({ orgUnitId: id })}>
        {(mic) => (
          <>
        <RefPicker
          label={t('stock.col.orgUnit')}
          value={value.orgUnitId}
          onChange={(orgUnitId) => onChange({ orgUnitId: orgUnitId ?? '' })}
          options={refOptions(orgUnits)}
          display="codeName"
          error={err('orgUnitId')}
          disabled={orgUnitFixed}
          hint={hints.orgUnitId ?? (orgUnitFixed ? t('stock.doc.orgUnitFixed') : undefined)}
          emptyState={value.orgUnitId === '' ? emptyStates.orgUnit : undefined}
          trailing={mic.button}
          placeholder={t('stock.doc.pick')}
          data-testid={`stock-picker-org-unit-${side}`}
        />
            {mic.block}
          </>
        )}
      </FieldMic>
      ) : (
      <RefPicker
        label={t('stock.col.orgUnit')}
        value={value.orgUnitId}
        onChange={(orgUnitId) => onChange({ orgUnitId: orgUnitId ?? '' })}
        options={refOptions(orgUnits)}
        display="codeName"
        error={err('orgUnitId')}
        disabled={orgUnitFixed}
        hint={hints.orgUnitId ?? (orgUnitFixed ? t('stock.doc.orgUnitFixed') : undefined)}
        emptyState={value.orgUnitId === '' ? emptyStates.orgUnit : undefined}
        data-testid={`stock-picker-org-unit-${side}`}
      />
      )}
      <FieldMic target="location" field={t('stock.col.location')} options={locations} onPick={(id) => onChange({ locationId: id })}>
        {(mic) => (
          <>
        <RefPicker
          label={t('stock.col.location')}
          value={value.locationId}
          onChange={(locationId) => onChange({ locationId: locationId ?? '' })}
          options={refOptions(locations)}
          error={err('locationId')}
          hint={hints.locationId}
          emptyState={value.locationId === '' ? emptyStates.location : undefined}
          trailing={mic.button}
          placeholder={t('stock.doc.pick')}
          data-testid={`stock-picker-location-${side}`}
        />
            {mic.block}
          </>
        )}
      </FieldMic>
      <FieldMic target="responsible" field={t('stock.col.responsible')} options={employees} onPick={(id) => onChange({ responsibleId: id })}>
        {(mic) => (
          <>
        <RefPicker
          label={t('stock.col.responsible')}
          value={value.responsibleId}
          onChange={(responsibleId) => onChange({ responsibleId: responsibleId ?? '' })}
          options={refOptions(employees)}
          error={err('responsibleId')}
          hint={hints.responsibleId}
          emptyState={value.responsibleId === '' ? emptyStates.responsible : undefined}
          trailing={mic.button}
          placeholder={t('stock.doc.pick')}
          data-testid={`stock-picker-responsible-${side}`}
        />
            {mic.block}
          </>
        )}
      </FieldMic>
      </div>
    </fieldset>
  )
}
