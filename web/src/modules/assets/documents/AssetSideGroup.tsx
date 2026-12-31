/** AssetSideGroup — T-1469 / C14 part 2. One side (From or To) of a change or hand over: a labelled group of the fields it
 *  shows. `bare` renders the same fields without the group frame (the shared department and location of a change, and the
 *  single side of a commission or write off). A refusal that names the whole side shows under the legend. The option
 *  lists come from the form, which loads each picker once.
 *  REQ-970: each field is the shared search-and-choose picker. The department is CODE - Name, the place and the persons
 *  the name first. The department and the responsible are required (no empty choice, no cross); the place and the user
 *  offer 'None' as the empty choice. A stored value the list does not hold stays visible by its name. */
import { Fragment, type ReactNode } from 'react'
import { useIntl } from 'react-intl'
import { DocEdit } from '@/components/ui/doc/DocLayout'
import { RefPicker } from '@/components/ui/RefPicker'
import { refOptions, useWithCurrent, type PickerOption, type PickerStatus } from '../assetsPickers'
import type { SideForm } from './documentForm'

export type SideField = keyof SideForm

/** One loaded list, as `usePickerState` answers it. */
export interface PickerList {
  options: PickerOption[]
  status: PickerStatus
}

export interface AssetSideGroupProps {
  side: 'from' | 'to'
  value: SideForm
  onChange: (patch: Partial<SideForm>) => void
  /** Message ids by key: `side.<side>` (whole group) and `side.<side>.<field>`. */
  errors: Record<string, string>
  fields: readonly SideField[]
  orgUnits: PickerList
  locations: PickerList
  employees: PickerList
  bare?: boolean
  /** Edit mode: this side's department is the document's department and cannot change. */
  orgUnitFixed?: boolean
}

export function AssetSideGroup({ side, value, onChange, errors, fields, orgUnits, locations, employees, bare, orgUnitFixed }: AssetSideGroupProps) {
  const intl = useIntl()
  const t = (id: string) => intl.formatMessage({ id })
  const err = (field: string) => (errors[`side.${side}.${field}`] ? t(errors[`side.${side}.${field}`]) : undefined)
  // the chosen record of a field this group does not draw is not asked for
  const held = (field: SideField) => (fields.includes(field) ? value[field] : '')
  const unitChoices = useWithCurrent('org_unit', orgUnits, held('orgUnitId'))
  const placeChoices = useWithCurrent('location_node', locations, held('locationId'))
  const responsibleChoices = useWithCurrent('org_employee', employees, held('responsibleId'))
  const userChoices = useWithCurrent('org_employee', employees, held('userId'))
  const none = { value: '', name: t('assets.doc.pickNone') }
  const person = t('assets.doc.personPlaceholder')
  const testId = (field: SideField) => `asset-doc-${side}-${field}`
  const set = (field: SideField) => (v: string | null) => onChange({ [field]: v ?? '' })
  const controls: Record<SideField, ReactNode> = {
    orgUnitId: (
      <RefPicker
        data-testid={testId('orgUnitId')}
        label={t('assets.reg.col.orgUnit')}
        value={value.orgUnitId}
        onChange={set('orgUnitId')}
        options={refOptions(unitChoices)}
        display="codeName"
        required
        error={err('orgUnitId')}
        disabled={orgUnitFixed}
        hint={orgUnitFixed ? t('assets.doc.orgUnitFixed') : undefined}
      />
    ),
    locationId: (
      <RefPicker data-testid={testId('locationId')} label={t('assets.reg.col.location')} value={value.locationId} onChange={set('locationId')} options={[none, ...refOptions(placeChoices)]} error={err('locationId')} optional />
    ),
    responsibleId: (
      <RefPicker data-testid={testId('responsibleId')} label={t('assets.reg.col.responsible')} value={value.responsibleId} onChange={set('responsibleId')} options={refOptions(responsibleChoices)} placeholder={person} required error={err('responsibleId')} />
    ),
    userId: (
      <RefPicker data-testid={testId('userId')} label={t('assets.reg.col.user')} value={value.userId} onChange={set('userId')} options={[none, ...refOptions(userChoices)]} placeholder={person} error={err('userId')} optional />
    ),
  }
  if (bare) {
    return (
      <>
        {fields.map((f) => (
          <DocEdit key={f} full>{controls[f]}</DocEdit>
        ))}
      </>
    )
  }
  const group = errors[`side.${side}`]
  const label = t(`assets.doc.side.${side}`)
  return (
    <fieldset data-testid={`side-${side}`} aria-label={label} className="lf-doc__group lf-doc__group--side">
      <legend>{label}</legend>
      {group && <p role="alert">{t(group)}</p>}
      <div className="lf-doc__fields">
        {fields.map((f) => (
          <Fragment key={f}>{controls[f]}</Fragment>
        ))}
      </div>
    </fieldset>
  )
}
